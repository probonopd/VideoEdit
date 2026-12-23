/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentTestClient.h"
#import "VEAgentSupport.h"

#include <errno.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

void
VETestRun (NSTimeInterval seconds)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while ([end timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop]
         runMode: NSDefaultRunLoopMode
      beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.005]];
}

int
VETestConnect (NSString *path)
{
  struct sockaddr_un address;
  memset (&address, 0, sizeof address);
  address.sun_family = AF_UNIX;
  strncpy (address.sun_path, [path fileSystemRepresentation],
           sizeof address.sun_path - 1);
  int fd = socket (AF_UNIX, SOCK_STREAM, 0);
  if (connect (fd, (struct sockaddr *) &address, sizeof address) == 0)
    return fd;
  close (fd);
  return -1;
}

void
VETestSend (int fd, NSString *text)
{
  NSData *data = [text dataUsingEncoding: NSUTF8StringEncoding];
  send (fd, [data bytes], [data length], MSG_NOSIGNAL);
}

NSString *
VETestReadLine (int fd, NSTimeInterval seconds)
{
  NSMutableData *line = [NSMutableData data];
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while ([end timeIntervalSinceNow] > 0)
    {
      char c;
      ssize_t n = recv (fd, &c, 1, MSG_DONTWAIT);
      if (n == 1 && c == '\n')
        return [[[NSString alloc] initWithData: line
                  encoding: NSUTF8StringEncoding] autorelease];
      if (n == 1)
        [line appendBytes: &c length: 1];
      else if (n == 0 || (errno != EAGAIN && errno != EINTR))
        return nil;
      else
        VETestRun (0.005);
    }
  return nil;
}

NSString *
VETestAsk (int fd, NSString *line)
{
  VETestSend (fd, [line stringByAppendingString: @"\n"]);
  return VETestReadLine (fd, 20.0);
}

NSDictionary *
VETestCall (int fd, NSString *method, NSDictionary *params)
{
  static int number = 100;
  NSString *answer = VETestAsk (fd, VEAgentJSONString (
    @{ @"jsonrpc": @"2.0", @"id": @(++number), @"method": method,
       @"params": params }));
  return answer != nil ? VEAgentJSONObject (answer, NULL) : nil;
}
