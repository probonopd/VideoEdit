/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEUploadLoopback.h"
#import "VEUploadErrors.h"
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

@implementation VEUploadLoopback
{
  int _listener;
  int _browser;
  int _port;
  volatile int _cancelled;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _listener = -1;
      _browser = -1;
    }
  return self;
}

- (void)dealloc
{
  [self close];
  [super dealloc];
}

- (BOOL)open
{
  [self close];
  _listener = socket(AF_INET, SOCK_STREAM, 0);
  if (_listener < 0)
    return NO;
  struct sockaddr_in address;
  memset(&address, 0, sizeof address);
  address.sin_family = AF_INET;
  /* Only this computer can reach it. */
  address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  address.sin_port = 0;
  socklen_t length = sizeof address;
  if (bind(_listener, (struct sockaddr *)&address, sizeof address) != 0
      || listen(_listener, 4) != 0
      || getsockname(_listener, (struct sockaddr *)&address, &length) != 0)
    {
      [self close];
      return NO;
    }
  _port = ntohs(address.sin_port);
  return YES;
}

- (int)port
{
  return _port;
}

- (NSString *)redirectURI
{
  return [NSString stringWithFormat: @"http://127.0.0.1:%d", _port];
}

- (void)cancel
{
  _cancelled = 1;
}

- (void)close
{
  if (_browser >= 0)
    close(_browser);
  if (_listener >= 0)
    close(_listener);
  _browser = -1;
  _listener = -1;
}

+ (NSDictionary *)fieldsOfQuery:(NSString *)query
{
  NSMutableDictionary *fields = [NSMutableDictionary dictionary];
  for (NSString *pair in [query componentsSeparatedByString: @"&"])
    {
      if ([pair length] == 0)
        continue;
      NSRange equals = [pair rangeOfString: @"="];
      NSString *name = equals.location == NSNotFound
        ? pair : [pair substringToIndex: equals.location];
      NSString *value = equals.location == NSNotFound
        ? @"" : [pair substringFromIndex: equals.location + 1];
      value = [value stringByReplacingOccurrencesOfString: @"+"
                                               withString: @" "];
      name = [name stringByReplacingPercentEscapesUsingEncoding:
                     NSUTF8StringEncoding];
      value = [value stringByReplacingPercentEscapesUsingEncoding:
                       NSUTF8StringEncoding];
      if (name == nil || value == nil)
        return nil;
      [fields setObject: value forKey: name];
    }
  return fields;
}

static NSString *Escaped(NSString *text)
{
  NSMutableString *out = [NSMutableString stringWithString: text ?: @""];
  NSRange all = NSMakeRange(0, 0);
  for (NSArray *pair in @[ @[ @"&", @"&amp;" ], @[ @"<", @"&lt;" ],
                           @[ @">", @"&gt;" ], @[ @"\"", @"&quot;" ] ])
    {
      all.length = [out length];
      [out replaceOccurrencesOfString: [pair objectAtIndex: 0]
                           withString: [pair objectAtIndex: 1]
                              options: 0
                                range: all];
    }
  return out;
}

static void Send(int fd, NSString *status, NSString *title, NSString *text)
{
  NSString *page = [NSString stringWithFormat:
    @"<!DOCTYPE html><html><head><meta charset=\"utf-8\">"
    @"<title>VideoEdit</title><style>body{font-family:sans-serif;"
    @"max-width:34em;margin:4em auto;padding:0 1em;line-height:1.5}"
    @"h1{font-size:1.4em}</style></head><body><h1>%@</h1><p>%@</p>"
    @"</body></html>", Escaped(title), Escaped(text)];
  NSData *body = [page dataUsingEncoding: NSUTF8StringEncoding];
  NSString *head = [NSString stringWithFormat:
    @"HTTP/1.1 %@\r\nContent-Type: text/html; charset=utf-8\r\n"
    @"Content-Length: %lu\r\nCache-Control: no-store\r\n"
    @"Connection: close\r\n\r\n", status, (unsigned long)[body length]];
  NSMutableData *all = [NSMutableData dataWithData:
    [head dataUsingEncoding: NSASCIIStringEncoding]];
  [all appendData: body];
  const char *bytes = [all bytes];
  size_t left = [all length];
  while (left > 0)
    {
      ssize_t wrote = send(fd, bytes, left, MSG_NOSIGNAL);
      if (wrote <= 0)
        break;
      bytes += wrote;
      left -= (size_t)wrote;
    }
  shutdown(fd, SHUT_WR);
}

/* The first line of the request, or nil. Waits at most five seconds. */
static NSString *RequestLine(int fd)
{
  struct timeval patience = { 5, 0 };
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &patience, sizeof patience);
  NSMutableData *data = [NSMutableData data];
  char buffer[2048];
  while ([data length] < 16384)
    {
      ssize_t got = recv(fd, buffer, sizeof buffer, 0);
      if (got <= 0)
        break;
      [data appendBytes: buffer length: (NSUInteger)got];
      if (memmem([data bytes], [data length], "\r\n\r\n", 4) != NULL)
        break;
    }
  NSString *text = [[[NSString alloc] initWithData: data
                                          encoding: NSISOLatin1StringEncoding]
                     autorelease];
  NSRange end = [text rangeOfString: @"\r\n"];
  return end.location == NSNotFound ? nil : [text substringToIndex: end.location];
}

- (NSString *)waitForCodeWithState:(NSString *)state
                           timeout:(NSTimeInterval)timeout
                             error:(NSError **)error
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: timeout];
  for (;;)
    {
      if (_cancelled)
        {
          *error = VEUploadMakeError(VEUploadErrorCancelled, nil);
          return nil;
        }
      if ([end timeIntervalSinceNow] <= 0.0)
        {
          *error = VEUploadMakeError(VEUploadErrorSignInTimedOut, nil);
          return nil;
        }
      fd_set set;
      FD_ZERO(&set);
      FD_SET(_listener, &set);
      struct timeval tick = { 0, 200000 };
      if (select(_listener + 1, &set, NULL, NULL, &tick) <= 0)
        continue;
      int fd = accept(_listener, NULL, NULL);
      if (fd < 0)
        continue;

      NSString *line = RequestLine(fd);
      NSArray *words = [line componentsSeparatedByString: @" "];
      NSString *target = [words count] == 3 ? [words objectAtIndex: 1] : nil;
      NSRange mark = target == nil ? NSMakeRange(NSNotFound, 0)
                                   : [target rangeOfString: @"?"];
      NSString *path = mark.location == NSNotFound
        ? target : [target substringToIndex: mark.location];
      NSDictionary *fields = mark.location == NSNotFound ? nil
        : [VEUploadLoopback fieldsOfQuery:
             [target substringFromIndex: mark.location + 1]];

      if (![[words firstObject] isEqualToString: @"GET"]
          || ![path isEqualToString: @"/"])
        {
          Send(fd, @"404 Not Found", UL(@"Nothing here"),
               UL(@"This address only finishes a sign-in of VideoEdit."));
          close(fd);
          continue;
        }
      /* An answer to a question that was not asked here: somebody else's,
       * or a forged one. Not used; the right one may still come. */
      if (![[fields objectForKey: @"state"] isEqualToString: state])
        {
          Send(fd, @"400 Bad Request", UL(@"This is not the sign-in"),
               UL(@"This page does not belong to the sign-in that "
                  @"VideoEdit is waiting for. Go back to VideoEdit and "
                  @"click Sign In again."));
          close(fd);
          continue;
        }
      NSString *refusal = [fields objectForKey: @"error"];
      NSString *code = [fields objectForKey: @"code"];
      if (refusal != nil || [code length] == 0)
        {
          Send(fd, @"200 OK", UL(@"Not signed in"),
               UL(@"VideoEdit was not allowed to upload videos. Nothing "
                  @"was changed. You can close this window."));
          close(fd);
          *error = VEUploadMakeError(VEUploadErrorSignInRefused, refusal);
          return nil;
        }
      _browser = fd;
      return code;
    }
}

- (void)answerWithTitle:(NSString *)title text:(NSString *)text
{
  if (_browser < 0)
    return;
  Send(_browser, @"200 OK", title, text);
  close(_browser);
  _browser = -1;
}

@end
