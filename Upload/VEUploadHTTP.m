/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEUploadHTTP.h"
#import "VEUploadEndpoints.h"
#import "VEUploadErrors.h"
#include <curl/curl.h>
#include <stdio.h>

/* An answer is JSON of a few hundred bytes; more than this is not one. */
static const NSUInteger kLargestAnswer = 4 * 1024 * 1024;

@implementation VEUploadRequest

+ (instancetype)requestWithMethod:(NSString *)method URL:(NSString *)url
{
  VEUploadRequest *request = [[[self alloc] init] autorelease];
  request.method = method;
  request.URL = url;
  request.headers = [NSMutableDictionary dictionary];
  request.timeout = 60.0;
  return request;
}

- (void)dealloc
{
  [_method release];
  [_URL release];
  [_headers release];
  [_body release];
  [_bodyFile release];
  [_progress release];
  [super dealloc];
}

- (void)setFormBody:(NSDictionary *)fields
{
  NSMutableArray *pairs = [NSMutableArray array];
  for (NSString *key in [[fields allKeys]
                          sortedArrayUsingSelector: @selector(compare:)])
    [pairs addObject: [NSString stringWithFormat: @"%@=%@",
      [VEUploadHTTP percentEncode: key],
      [VEUploadHTTP percentEncode: [fields objectForKey: key]]]];
  self.body = [[pairs componentsJoinedByString: @"&"]
                dataUsingEncoding: NSUTF8StringEncoding];
  [_headers setObject: @"application/x-www-form-urlencoded"
               forKey: @"Content-Type"];
}

- (void)setJSONBody:(id)object
{
  NSData *data = [NSJSONSerialization dataWithJSONObject: object
                                                 options: 0
                                                   error: NULL];
  if (data == nil)
    [NSException raise: NSInvalidArgumentException
                format: @"not JSON: %@", [object class]];
  self.body = data;
  [_headers setObject: @"application/json; charset=UTF-8"
               forKey: @"Content-Type"];
}

@end

@implementation VEUploadResponse

- (void)dealloc
{
  [_headers release];
  [_body release];
  [super dealloc];
}

- (NSDictionary *)JSON
{
  if ([_body length] == 0)
    return nil;
  id object = [NSJSONSerialization JSONObjectWithData: _body
                                              options: 0
                                                error: NULL];
  return [object isKindOfClass: [NSDictionary class]] ? object : nil;
}

@end

/* What the callbacks of one request share. */
typedef struct
{
  FILE *file;
  unsigned long long left;
  NSMutableData *answer;
  NSMutableDictionary *headers;
  volatile int *cancelled;
  void (^progress)(unsigned long long);
  BOOL tooLong;
} Transfer;

static size_t ReadBody(char *buffer, size_t size, size_t count, void *context)
{
  Transfer *transfer = context;
  size_t wanted = size * count;
  if (transfer->file == NULL || transfer->left == 0)
    return 0;
  if (wanted > transfer->left)
    wanted = (size_t)transfer->left;
  size_t got = fread(buffer, 1, wanted, transfer->file);
  if (got < wanted)
    /* The file ended before the part that was promised. */
    return CURL_READFUNC_ABORT;
  transfer->left -= got;
  return got;
}

static size_t WriteAnswer(char *data, size_t size, size_t count, void *context)
{
  Transfer *transfer = context;
  if ([transfer->answer length] + size * count > kLargestAnswer)
    {
      transfer->tooLong = YES;
      return 0;
    }
  [transfer->answer appendBytes: data length: size * count];
  return size * count;
}

static size_t WriteHeader(char *data, size_t size, size_t count, void *context)
{
  Transfer *transfer = context;
  NSString *line = [[[NSString alloc] initWithBytes: data
                                             length: size * count
                                           encoding: NSISOLatin1StringEncoding]
                     autorelease];
  NSRange colon = [line rangeOfString: @":"];
  if (colon.location != NSNotFound)
    {
      NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
      NSString *name = [[[line substringToIndex: colon.location]
        stringByTrimmingCharactersInSet: space] lowercaseString];
      NSString *value = [[line substringFromIndex: colon.location + 1]
        stringByTrimmingCharactersInSet: space];
      [transfer->headers setObject: value forKey: name];
    }
  return size * count;
}

static int Progress(void *context, curl_off_t downloadTotal,
                    curl_off_t downloaded, curl_off_t uploadTotal,
                    curl_off_t uploaded)
{
  (void)downloadTotal;
  (void)downloaded;
  (void)uploadTotal;
  Transfer *transfer = context;
  if (*transfer->cancelled)
    return 1;
  if (transfer->progress != nil)
    transfer->progress((unsigned long long)uploaded);
  return 0;
}

@implementation VEUploadHTTP
{
  VEUploadEndpoints *_endpoints;
  volatile int _cancelled;
}

+ (void)initialize
{
  if (self == [VEUploadHTTP class])
    curl_global_init(CURL_GLOBAL_DEFAULT);
}

+ (NSString *)percentEncode:(NSString *)string
{
  NSMutableString *out = [NSMutableString string];
  const unsigned char *bytes = (const unsigned char *)[string UTF8String];
  for (; *bytes != 0; bytes++)
    {
      unsigned char c = *bytes;
      if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
          || (c >= '0' && c <= '9') || c == '-' || c == '.' || c == '_'
          || c == '~')
        [out appendFormat: @"%c", c];
      else
        [out appendFormat: @"%%%02X", c];
    }
  return out;
}

- (instancetype)initWithEndpoints:(VEUploadEndpoints *)endpoints
{
  self = [super init];
  if (self != nil)
    _endpoints = [endpoints retain];
  return self;
}

- (void)dealloc
{
  [_endpoints release];
  [super dealloc];
}

- (void)cancel
{
  _cancelled = 1;
}

- (BOOL)isCancelled
{
  return _cancelled != 0;
}

static NSError *ErrorOfCurl(CURLcode code, const char *text)
{
  NSString *reason = [NSString stringWithFormat: @"curl %d: %s", (int)code,
    text[0] != 0 ? text : curl_easy_strerror(code)];
  switch (code)
    {
      case CURLE_ABORTED_BY_CALLBACK:
        return VEUploadMakeError(VEUploadErrorCancelled, nil);
      case CURLE_PEER_FAILED_VERIFICATION:
      case CURLE_SSL_CONNECT_ERROR:
      case CURLE_SSL_CERTPROBLEM:
      case CURLE_SSL_CIPHER:
      case CURLE_SSL_CACERT_BADFILE:
      case CURLE_SSL_ISSUER_ERROR:
      case CURLE_SSL_PINNEDPUBKEYNOTMATCH:
      case CURLE_SSL_INVALIDCERTSTATUS:
      case CURLE_USE_SSL_FAILED:
      case CURLE_SSL_ENGINE_NOTFOUND:
      case CURLE_SSL_ENGINE_SETFAILED:
      case CURLE_SSL_ENGINE_INITFAILED:
      case CURLE_SSL_CRL_BADFILE:
      case CURLE_SSL_SHUTDOWN_FAILED:
        return VEUploadMakeError(VEUploadErrorCertificate, reason);
      case CURLE_READ_ERROR:
        return VEUploadMakeError(VEUploadErrorFileChanged, reason);
      case CURLE_UNSUPPORTED_PROTOCOL:
      case CURLE_URL_MALFORMAT:
      case CURLE_OUT_OF_MEMORY:
      case CURLE_FAILED_INIT:
        return VEUploadMakeError(VEUploadErrorUnexpectedAnswer, reason);
      default:
        /* No name, no route, refused, reset, time-out, nothing came. */
        return VEUploadMakeError(VEUploadErrorNoNetwork, reason);
    }
}

- (VEUploadResponse *)send:(VEUploadRequest *)request error:(NSError **)error
{
  NSError *ignored = nil;
  if (error == NULL)
    error = &ignored;
  if (_cancelled)
    {
      *error = VEUploadMakeError(VEUploadErrorCancelled, nil);
      return nil;
    }
  if (![_endpoints allowsURL: request.URL])
    {
      /* Without the address: it may carry the key of a session. */
      *error = VEUploadMakeError(VEUploadErrorUnexpectedAnswer,
                                 @"an address that is not one of Google");
      return nil;
    }

  Transfer transfer;
  memset(&transfer, 0, sizeof transfer);
  transfer.answer = [NSMutableData data];
  transfer.headers = [NSMutableDictionary dictionary];
  transfer.cancelled = &_cancelled;
  transfer.progress = request.progress;

  if (request.bodyFile != nil)
    {
      transfer.file = fopen([request.bodyFile fileSystemRepresentation], "rb");
      if (transfer.file == NULL
          || fseeko(transfer.file, (off_t)request.bodyOffset, SEEK_SET) != 0)
        {
          if (transfer.file != NULL)
            fclose(transfer.file);
          *error = VEUploadMakeError(VEUploadErrorFileMissing, nil);
          return nil;
        }
      transfer.left = request.bodyLength;
    }

  CURL *curl = curl_easy_init();
  if (curl == NULL)
    [NSException raise: NSInternalInconsistencyException
                format: @"curl_easy_init failed"];
  char text[CURL_ERROR_SIZE];
  text[0] = 0;
  struct curl_slist *list = NULL;

  curl_easy_setopt(curl, CURLOPT_URL, [request.URL UTF8String]);
  curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, text);
  curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
  /* Always, and nothing in this file can change it. */
  curl_easy_setopt(curl, CURLOPT_SSL_VERIFYPEER, 1L);
  curl_easy_setopt(curl, CURLOPT_SSL_VERIFYHOST, 2L);
  curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 0L);
  if ([_endpoints isStandIn])
    {
      curl_easy_setopt(curl, CURLOPT_PROTOCOLS_STR, "http");
      curl_easy_setopt(curl, CURLOPT_PROXY, "");
    }
  else
    curl_easy_setopt(curl, CURLOPT_PROTOCOLS_STR, "https");
  curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 30L);
  if (request.timeout > 0.0)
    curl_easy_setopt(curl, CURLOPT_TIMEOUT, (long)request.timeout);
  /* A connection that carries nothing for a minute is dead. */
  curl_easy_setopt(curl, CURLOPT_LOW_SPEED_LIMIT, 1L);
  curl_easy_setopt(curl, CURLOPT_LOW_SPEED_TIME, 60L);
  curl_easy_setopt(curl, CURLOPT_USERAGENT, "VideoEdit");
  curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, WriteAnswer);
  curl_easy_setopt(curl, CURLOPT_WRITEDATA, &transfer);
  curl_easy_setopt(curl, CURLOPT_HEADERFUNCTION, WriteHeader);
  curl_easy_setopt(curl, CURLOPT_HEADERDATA, &transfer);
  curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, Progress);
  curl_easy_setopt(curl, CURLOPT_XFERINFODATA, &transfer);
  curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 0L);

  if (request.bodyFile != nil || request.emptyBody)
    {
      curl_easy_setopt(curl, CURLOPT_UPLOAD, 1L);
      curl_easy_setopt(curl, CURLOPT_READFUNCTION, ReadBody);
      curl_easy_setopt(curl, CURLOPT_READDATA, &transfer);
      curl_easy_setopt(curl, CURLOPT_INFILESIZE_LARGE,
                       (curl_off_t)(request.bodyFile != nil
                                    ? request.bodyLength : 0));
    }
  else if (request.body != nil)
    {
      curl_easy_setopt(curl, CURLOPT_POSTFIELDS, [request.body bytes]);
      curl_easy_setopt(curl, CURLOPT_POSTFIELDSIZE_LARGE,
                       (curl_off_t)[request.body length]);
    }
  curl_easy_setopt(curl, CURLOPT_CUSTOMREQUEST, [request.method UTF8String]);

  /* No "Expect: 100-continue" pause before a body. */
  list = curl_slist_append(list, "Expect:");
  for (NSString *name in request.headers)
    list = curl_slist_append(list, [[NSString stringWithFormat: @"%@: %@",
      name, [request.headers objectForKey: name]] UTF8String]);
  curl_easy_setopt(curl, CURLOPT_HTTPHEADER, list);

  CURLcode code = curl_easy_perform(curl);
  long status = 0;
  curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status);
  curl_slist_free_all(list);
  curl_easy_cleanup(curl);
  if (transfer.file != NULL)
    fclose(transfer.file);

  if (_cancelled)
    {
      *error = VEUploadMakeError(VEUploadErrorCancelled, nil);
      return nil;
    }
  if (transfer.tooLong)
    {
      *error = VEUploadMakeError(VEUploadErrorUnexpectedAnswer,
                                 @"the answer is too long");
      return nil;
    }
  /* A server may answer and close before it has read the whole body (a
   * 503 in the middle of a piece): the answer counts. */
  if (code != CURLE_OK && !(status >= 400 && code == CURLE_SEND_ERROR))
    {
      *error = ErrorOfCurl(code, text);
      return nil;
    }
  VEUploadResponse *response = [[[VEUploadResponse alloc] init] autorelease];
  response.status = status;
  response.headers = transfer.headers;
  response.body = transfer.answer;
  return response;
}

@end
