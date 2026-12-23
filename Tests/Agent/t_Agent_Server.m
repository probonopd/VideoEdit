/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The socket of the AI interface: only for the user, one request after the
 * other on the main thread, "busy" while a dialog is open, and no silent
 * connection can keep others out. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEAgentServer.h"
#import "VEAgentSupport.h"
#import "VEAgentTestClient.h"

#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <errno.h>
#include <unistd.h>

@interface Echo : NSObject <VEAgentServerDelegate>
{
@public
  int deepest, depth, carriedOut;
}
@end

@implementation Echo
- (id)agentServer:(VEAgentServer *)server
       callMethod:(NSString *)method
           params:(NSDictionary *)params
            error:(NSError **)error
{
  if (![NSThread isMainThread])
    [NSException raise: NSGenericException format: @"not the main thread"];
  carriedOut++;
  if ([method isEqualToString: @"who"])
    return @{ @"who": server.currentClient };
  if ([method isEqualToString: @"echo"])
    return params;
  if ([method isEqualToString: @"spin"])
    {
      depth++;
      deepest = MAX (deepest, depth);
      VETestRun (0.2);
      depth--;
      return @{};
    }
  if ([method isEqualToString: @"raise"])
    [NSException raise: NSRangeException format: @"beyond the end"];
  if ([method isEqualToString: @"infinite"])
    return @{ @"n": @(1.0 / 0.0) };
  if ([method isEqualToString: @"operation"])
    *error = VEAgentOperationError (3, @"There is no clip x.");
  else
    *error = VEAgentError (VEAgentErrorUnknownMethod, @"unknown");
  return nil;
}
@end

static BOOL
Has (NSString *text, NSString *part)
{
  return text != nil && [text rangeOfString: part].location != NSNotFound;
}

static void
TestRequests (NSString *path, Echo *echo, VEAgentServer *server)
{
  int fd = VETestConnect (path);
  PASS (fd >= 0, "a client connects");
  PASS_EQUAL (VETestAsk (fd, @"{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":"
    @"\"echo\",\"params\":{\"b\":0.1,\"a\":[1,true,null,\"\\ud83c\\udfac "
    @"\\u00fc\\n\"]}}"),
    @"{\"id\":1,\"jsonrpc\":\"2.0\",\"result\":{\"a\":[1,true,null,"
    @"\"\U0001F3AC \u00fc\\n\"],\"b\":0.1}}",
    "a request gets its answer, with every kind of value");
  PASS_EQUAL (VETestAsk (fd,
    @"{\"jsonrpc\":\"2.0\",\"id\":\"x\",\"method\":\"operation\"}"),
    @"{\"error\":{\"code\":-32001,\"data\":{\"operation\":3},\"message\":"
    @"\"There is no clip x.\"},\"id\":\"x\",\"jsonrpc\":\"2.0\"}",
    "an error has code, message and the number of the operation");
  PASS (Has (VETestAsk (fd, @"{\"id\":2,\"method\":\"nope\"}"), @"-32601"),
        "an unknown method");
  PASS (Has (VETestAsk (fd, @"this is not json"), @"-32700"), "no JSON");
  PASS (Has (VETestAsk (fd, @"{\"id\":3,\"params\":[]}"), @"-32600"),
        "no method");
  PASS (Has (VETestAsk (fd, @"[]"), @"-32600"), "no object");
  int before = echo->carriedOut;
  PASS (Has (VETestAsk (fd, @"{\"method\":\"echo\"}"), @"-32600")
          && echo->carriedOut == before,
        "a request without an id is not carried out");
  PASS (Has (VETestAsk (fd, @"{\"id\":4,\"method\":\"echo\"}\r"),
             @"\"id\":4"), "a line may end with CR LF");
  PASS (Has (VETestAsk (fd, @"{\"id\":5,\"method\":\"raise\"}"),
             @"beyond the end"), "an exception is an answer, not the end");
  PASS (Has (VETestAsk (fd, @"{\"id\":6,\"method\":\"infinite\"}"),
             @"-32603"), "so is an answer that JSON does not know");

  VETestSend (fd, @"{\"id\":7,\"method\":\"echo\"}\n{\"id\":8,\"met");
  PASS (Has (VETestReadLine (fd, 5), @"\"id\":7"), "two lines at once");
  VETestSend (fd, @"hod\":\"echo\"}\n");
  PASS (Has (VETestReadLine (fd, 5), @"\"id\":8"), "a line in two parts");

  int other = VETestConnect (path);
  VETestSend (fd, @"{\"id\":9,\"method\":\"spin\"}\n");
  VETestSend (other, @"{\"id\":10,\"method\":\"spin\"}\n");
  PASS (Has (VETestReadLine (fd, 5), @"\"id\":9")
          && Has (VETestReadLine (other, 5), @"\"id\":10")
          && echo->deepest == 1,
        "two clients are answered one after the other (%d)", echo->deepest);
  close (other);

  other = VETestConnect (path);
  NSString *who = VETestAsk (fd, @"{\"id\":1,\"method\":\"who\"}");
  PASS (Has (who, @"connection-")
          && [who isEqual: VETestAsk (fd, @"{\"id\":1,\"method\":\"who\"}")]
          && ![who isEqual:
                VETestAsk (other, @"{\"id\":1,\"method\":\"who\"}")]
          && server.currentClient == nil, "each connection is a client");
  PASS (Has (VETestAsk (other, @"{\"id\":1,\"method\":\"who\",\"session\":"
                        @"\"0123456789abcdef\"}"), @"0123456789abcdef")
          && Has (VETestAsk (other, @"{\"id\":1,\"method\":\"who\","
                             @"\"session\":\"1\"}"), @"connection-"),
        "unless it names a session that cannot be guessed");
  close (other);

  server.maximumRequestBytes = 4096;
  NSString *big = [@"" stringByPaddingToLength: 5000 withString: @"x"
                               startingAtIndex: 0];
  PASS (Has (VETestAsk (fd, big), @"4096 bytes"), "too long is refused");
  PASS (VETestReadLine (fd, 2) == nil, "and the connection closed");
  close (fd);
}

static void
TestBusy (NSString *path, Echo *echo, VEAgentServer *server)
{
  int fd = VETestConnect (path);
  server.patience = 0.3;
  int before = echo->carriedOut;
  VETestSend (fd, @"{\"id\":1,\"method\":\"echo\"}\n");
  /* What a dialog does: the loop runs, but not in the default mode. */
  NSTimer *timer = [NSTimer timerWithTimeInterval: 0.05 target: echo
    selector: @selector (description) userInfo: nil repeats: YES];
  [[NSRunLoop currentRunLoop] addTimer: timer forMode: @"Dialog"];
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 0.8];
  while ([end timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: @"Dialog" beforeDate: end];
  [timer invalidate];
  PASS (Has (VETestReadLine (fd, 0.05), @"-32005"),
        "while a dialog is open the answer is busy");
  VETestRun (0.2);
  PASS (echo->carriedOut == before,
        "and the request is not carried out afterwards");
  server.patience = 4.0;
  PASS (Has (VETestAsk (fd, @"{\"id\":2,\"method\":\"echo\"}"), @"result"),
        "the next one is answered again");
  close (fd);
}

static void
TestConnections (NSString *path, VEAgentServer *server)
{
  int silent[8];
  for (int i = 0; i < 8; i++)
    {
      silent[i] = VETestConnect (path);
      VETestRun (0.02);
    }
  int fd = VETestConnect (path);
  PASS (Has (VETestAsk (fd, @"{\"id\":1,\"method\":\"echo\"}"), @"result"),
        "eight silent connections do not keep a ninth out");
  PASS (VETestReadLine (silent[0], 1) == nil
          && Has (VETestAsk (silent[7], @"{\"id\":2,\"method\":\"echo\"}"),
                  @"result"),
        "the one that was silent longest had to go");
  for (int i = 0; i < 8; i++)
    close (silent[i]);
  close (fd);
  VETestRun (0.1);

  server.idleTime = 0.2;
  fd = VETestConnect (path);
  NSDate *start = [NSDate date];
  VETestReadLine (fd, 5);
  PASS (-[start timeIntervalSinceNow] < 2.0, "a silent one is closed");
  server.idleTime = 600.0;
  close (fd);
}

/* What another user on this computer gets, once the folder and the socket
 * let them in: 0 when the connection is closed on them. */
static int
AskAsSomebodyElse (const char *folder, const char *name)
{
  static const char request[] = "{\"id\":1,\"method\":\"echo\"}\n";
  struct sockaddr_un address;
  struct timeval limit = { 5, 0 };
  char answer;
  memset (&address, 0, sizeof address);
  address.sun_family = AF_UNIX;
  strncpy (address.sun_path, name, sizeof address.sun_path - 1);
  int fd = socket (AF_UNIX, SOCK_STREAM, 0);
  setsockopt (fd, SOL_SOCKET, SO_RCVTIMEO, &limit, sizeof limit);
  /* From inside: the folders above are closed to others, too. */
  if (chdir (folder) != 0 || setuid (65534) != 0
      || connect (fd, (struct sockaddr *) &address, sizeof address) != 0)
    return 2;
  /* It may be closed already. */
  if (send (fd, request, sizeof request - 1, MSG_NOSIGNAL) < 0)
    return 0;
  ssize_t got = read (fd, &answer, 1);
  if (got > 0)
    return 1;
  return got == 0 || errno == ECONNRESET ? 0 : 3;
}

static void
TestOtherUser (NSString *folder, NSString *path, Echo *echo)
{
  if (geteuid () != 0)
    {
      NSLog (@"Not root: a connection of another user is not tried");
      return;
    }
  const char *name = [path fileSystemRepresentation];
  chmod ([folder fileSystemRepresentation], 0755);
  chmod (name, 0666);
  int before = echo->carriedOut, status = -1;
  pid_t child = fork ();
  if (child == 0)
    _exit (AskAsSomebodyElse ([folder fileSystemRepresentation],
                              [[path lastPathComponent] UTF8String]));
  while (waitpid (child, &status, WNOHANG) == 0)
    VETestRun (0.02);
  PASS (WIFEXITED (status) && WEXITSTATUS (status) == 0,
        "the connection of another user is closed without an answer (%d)",
        WEXITSTATUS (status));
  PASS (echo->carriedOut == before, "and nothing is carried out for them");
  chmod (name, 0600);
  chmod ([folder fileSystemRepresentation], 0700);
}

int
main (void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *folder = [NSTemporaryDirectory () stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-agent-%d", (int) getpid ()]];
  NSString *path = [folder stringByAppendingPathComponent: @"agent.sock"];
  Echo *echo = [[Echo new] autorelease];
  VEAgentServer *server =
    [[VEAgentServer alloc] initWithSocketPath: path delegate: echo];
  NSError *error = nil;
  struct stat info;
  PASS ([server startWithError: &error], "the server starts");
  PASS (lstat ([path fileSystemRepresentation], &info) == 0
          && S_ISSOCK (info.st_mode) && (info.st_mode & 0777) == 0600,
        "the socket is only for the user");
  PASS (lstat ([folder fileSystemRepresentation], &info) == 0
          && (info.st_mode & 0777) == 0700, "so is its folder");

  TestRequests (path, echo, server);
  TestOtherUser (folder, path, echo);
  TestBusy (path, echo, server);
  TestConnections (path, server);

  VEAgentServer *second =
    [[VEAgentServer alloc] initWithSocketPath: path delegate: echo];
  PASS (![second startWithError: &error]
          && Has ([error localizedDescription], @"Another VideoEdit"),
        "a second server at the same path is refused");
  [second release];
  int fd = VETestConnect (path);
  int before = echo->carriedOut;
  VETestSend (fd, @"{\"id\":1,\"method\":\"echo\"}\n");
  usleep (100000);
  [server stop];
  VETestRun (0.2);
  PASS (echo->carriedOut == before, "nothing is carried out after the end");
  PASS (lstat ([path fileSystemRepresentation], &info) != 0
          && VETestConnect (path) < 0, "the socket is gone");
  PASS ([server startWithError: &error] && VETestConnect (path) >= 0,
        "it can be started again");
  [server stop];
  [server release];
  close (fd);

  int stale = socket (AF_UNIX, SOCK_STREAM, 0);
  struct sockaddr_un address;
  memset (&address, 0, sizeof address);
  address.sun_family = AF_UNIX;
  strncpy (address.sun_path, [path fileSystemRepresentation],
           sizeof address.sun_path - 1);
  bind (stale, (struct sockaddr *) &address, sizeof address);
  close (stale);
  server = [[VEAgentServer alloc] initWithSocketPath: path delegate: echo];
  PASS ([server startWithError: &error],
        "a socket left by a crash is replaced");
  [server stop];
  [server release];

  NSString *plain = [folder stringByAppendingPathComponent: @"plain"];
  [@"keep me" writeToFile: plain atomically: NO
                 encoding: NSUTF8StringEncoding error: NULL];
  server = [[VEAgentServer alloc] initWithSocketPath: plain delegate: echo];
  PASS (![server startWithError: &error]
          && [[NSString stringWithContentsOfFile: plain
                encoding: NSUTF8StringEncoding error: NULL]
                isEqualToString: @"keep me"],
        "a file in the way is left alone");
  [server release];
  chmod ([folder fileSystemRepresentation], 0777);
  server = [[VEAgentServer alloc] initWithSocketPath: path delegate: echo];
  PASS (![server startWithError: &error],
        "a folder that others can write to is refused");
  [server release];
  server = [[VEAgentServer alloc] initWithSocketPath:
    [folder stringByAppendingPathComponent:
      [@"" stringByPaddingToLength: 120 withString: @"x"
                   startingAtIndex: 0]] delegate: echo];
  PASS (![server startWithError: &error], "a path too long for a socket");
  [server release];
  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [arp release];
  return 0;
}
