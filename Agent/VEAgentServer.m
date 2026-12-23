/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* struct ucred, the user at the other end, is only declared with
 * _GNU_SOURCE, before any system header. */
#if defined(__linux__) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE 1
#endif
#import "VEAgentServer.h"
#import "VEAgentSupport.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>
#include <sys/un.h>
#include <unistd.h>

/* Long enough that nobody guesses the session of another client. */
static const NSUInteger kShortestSession = 16;
static const NSUInteger kLongestSession = 64;
static const NSUInteger kMaximumConnections = 8;
/* A client that does not read its answer must not hold its thread. */
static const int kWriteTimeout = 30;

typedef NS_ENUM(NSInteger, VERequestState)
{
  VERequestWaiting = 0,
  VERequestRunning,
  VERequestAnswered,
  /* The connection gave up before the main thread had time. */
  VERequestWithdrawn
};

/* One request on its way from the thread of a connection to the main thread
 * and back. The condition guards the rest. */
@interface VEAgentRequest : NSObject
{
@public
  NSCondition *_condition;
  VERequestState _state;
  NSString *_method;
  NSDictionary *_params;
  NSString *_client;
  id _result;
  NSError *_error;
}
@end

@implementation VEAgentRequest

- (instancetype)initWithMethod:(NSString *)method params:(NSDictionary *)params
{
  self = [super init];
  if (self != nil)
    {
      _condition = [NSCondition new];
      _method = [method copy];
      _params = [params retain];
    }
  return self;
}

- (void)dealloc
{
  [_condition release];
  [_method release];
  [_params release];
  [_client release];
  [_result release];
  [_error release];
  [super dealloc];
}

@end

@interface VEAgentConnection : NSObject
{
@public
  int _socket;
  /* Its client, when the requests do not say. */
  NSString *_name;
  /* Guarded by the server's list of connections. */
  BOOL _working;
  NSTimeInterval _lastUsed;
}
@end

@implementation VEAgentConnection

- (void)dealloc
{
  [_name release];
  [super dealloc];
}

@end

static BOOL
VEFillAddress (NSString *path, struct sockaddr_un *address)
{
  const char *name = [path fileSystemRepresentation];
  memset (address, 0, sizeof *address);
  address->sun_family = AF_UNIX;
  if (name == NULL || strlen (name) >= sizeof address->sun_path)
    return NO;
  strncpy (address->sun_path, name, sizeof address->sun_path - 1);
  return YES;
}

/* The user at the other end, or (uid_t) -1. */
static uid_t
VEUserAtOtherEnd (int fd)
{
#if defined(__linux__)
  struct ucred user;
  socklen_t length = sizeof user;
  if (getsockopt (fd, SOL_SOCKET, SO_PEERCRED, &user, &length) == 0)
    return user.uid;
  return (uid_t) -1;
#else
  uid_t user = (uid_t) -1;
  gid_t group;
  if (getpeereid (fd, &user, &group) != 0)
    return (uid_t) -1;
  return user;
#endif
}

static BOOL
VEWriteLine (int fd, id answer)
{
  NSData *data = [[VEAgentJSONString (answer) stringByAppendingString: @"\n"]
       dataUsingEncoding: NSUTF8StringEncoding
    allowLossyConversion: YES];
  const char *bytes = [data bytes];
  size_t length = [data length];
  while (length > 0)
    {
      ssize_t n = send (fd, bytes, length, MSG_NOSIGNAL);
      if (n < 0 && errno == EINTR)
        continue;
      if (n <= 0)
        return NO;
      bytes += n;
      length -= (size_t) n;
    }
  return YES;
}

static NSDictionary *
VEErrorAnswer (id identifier, NSError *error)
{
  NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"code": @([error code]),
       @"message": [error localizedDescription] }];
  NSMutableDictionary *data =
    [NSMutableDictionary dictionaryWithDictionary: [error userInfo]];
  [data removeObjectForKey: NSLocalizedDescriptionKey];
  if ([data count] > 0)
    answer[@"data"] = data;
  return @{ @"jsonrpc": @"2.0", @"id": identifier ?: [NSNull null],
            @"error": answer };
}

static NSTimeInterval
VENow (void)
{
  return [NSDate timeIntervalSinceReferenceDate];
}

@implementation VEAgentServer
{
  id<VEAgentServerDelegate> _delegate;
  int _listener;
  int _wakePipe[2];
  NSMutableArray<VEAgentConnection *> *_connections;
  dev_t _socketDevice;
  ino_t _socketNumber;
  NSUInteger _connectionsTaken;
  /* Main thread only. */
  NSMutableArray<VEAgentRequest *> *_queue;
  BOOL _answering;
}

+ (NSString *)defaultSocketPath
{
  const char *chosen = getenv ("VIDEOEDIT_AGENT_SOCKET");
  if (chosen != NULL && chosen[0] != '\0')
    return [NSString stringWithUTF8String: chosen];
  return [[NSHomeDirectory () stringByAppendingPathComponent: @".videoedit"]
    stringByAppendingPathComponent: @"agent.sock"];
}

- (instancetype)initWithSocketPath:(NSString *)path
                          delegate:(id<VEAgentServerDelegate>)delegate
{
  self = [super init];
  if (self != nil)
    {
      _socketPath = [path copy];
      _delegate = delegate;
      _maximumRequestBytes = 1024 * 1024;
      _patience = 4.0;
      _idleTime = 600.0;
      _listener = -1;
      _wakePipe[0] = _wakePipe[1] = -1;
      _connections = [NSMutableArray new];
      _queue = [NSMutableArray new];
    }
  return self;
}

- (void)dealloc
{
  [self stop];
  [_socketPath release];
  [_connections release];
  [_queue release];
  [super dealloc];
}

#pragma mark - Starting and stopping

- (NSError *)errorWithFormat:(NSString *)format, ...
{
  va_list ap;
  va_start (ap, format);
  NSString *text = [[[NSString alloc] initWithFormat: format
                                           arguments: ap] autorelease];
  va_end (ap);
  return VEAgentError (VEAgentErrorRefused, @"%@", text);
}

- (NSError *)problemWithFolder
{
  NSString *folder = [_socketPath stringByDeletingLastPathComponent];
  const char *name = [folder fileSystemRepresentation];
  struct stat info;
  if (lstat (name, &info) != 0)
    {
      if (mkdir (name, 0700) == 0)
        return nil;
      return [self errorWithFormat:
        _(@"The folder %@ cannot be made: %s."), folder, strerror (errno)];
    }
  /* Where others can write they could put a socket of their own. */
  if (!S_ISDIR (info.st_mode) || info.st_uid != geteuid ()
      || (info.st_mode & (S_IWGRP | S_IWOTH)) != 0)
    return [self errorWithFormat:
      _(@"The folder %@ must belong to you, and nobody else may be able to "
        @"write to it."), folder];
  return nil;
}

/* What stands in the way at the path of the socket; removes one that nobody
 * answers at any more. */
- (NSError *)problemWithOldSocket:(const struct sockaddr_un *)address
{
  struct stat info;
  if (lstat (address->sun_path, &info) != 0)
    return nil;
  if (!S_ISSOCK (info.st_mode))
    return [self errorWithFormat:
      _(@"%@ is in the way. It is not a socket and was left alone."),
      _socketPath];
  int probe = socket (AF_UNIX, SOCK_STREAM, 0);
  BOOL alive = probe >= 0
    && connect (probe, (const struct sockaddr *) address,
                sizeof *address) == 0;
  if (probe >= 0)
    close (probe);
  if (alive)
    return [self errorWithFormat:
      _(@"Another VideoEdit is already connected to AI agents. Only one at a "
        @"time can be.")];
  unlink (address->sun_path);
  return nil;
}

- (NSError *)openSocketAt:(const struct sockaddr_un *)address
{
  int fd = socket (AF_UNIX, SOCK_STREAM, 0);
  if (fd < 0)
    return [self errorWithFormat: _(@"The socket %@ cannot be opened: %s."),
                 _socketPath, strerror (errno)];
  fcntl (fd, F_SETFD, FD_CLOEXEC);
  mode_t usual = umask (0077);
  int bound = bind (fd, (const struct sockaddr *) address, sizeof *address);
  umask (usual);
  if (bound != 0 || chmod (address->sun_path, 0600) != 0
      || listen (fd, 4) != 0 || pipe (_wakePipe) != 0)
    {
      NSError *problem =
        [self errorWithFormat: _(@"The socket %@ cannot be opened: %s."),
              _socketPath, strerror (errno)];
      close (fd);
      if (bound == 0)
        unlink (address->sun_path);
      return problem;
    }
  fcntl (_wakePipe[0], F_SETFD, FD_CLOEXEC);
  fcntl (_wakePipe[1], F_SETFD, FD_CLOEXEC);
  struct stat info;
  if (lstat (address->sun_path, &info) == 0)
    {
      _socketDevice = info.st_dev;
      _socketNumber = info.st_ino;
    }
  _listener = fd;
  return nil;
}

- (BOOL)startWithError:(NSError **)error
{
  if (_listener >= 0)
    return YES;
  struct sockaddr_un address;
  NSError *problem = nil;
  if (!VEFillAddress (_socketPath, &address))
    problem = [self errorWithFormat:
      _(@"The path of the socket is too long: %@"), _socketPath];
  if (problem == nil)
    problem = [self problemWithFolder];
  if (problem == nil)
    problem = [self problemWithOldSocket: &address];
  if (problem == nil)
    problem = [self openSocketAt: &address];
  if (problem != nil)
    {
      if (error != NULL)
        *error = problem;
      return NO;
    }
  _running = YES;
  [NSThread detachNewThreadSelector: @selector (acceptConnections:)
                           toTarget: self
                         withObject: @[ @(_listener), @(_wakePipe[0]) ]];
  return YES;
}

- (void)stop
{
  if (_listener < 0)
    return;
  _running = NO;
  /* The thread that accepts closes both of its ends when it wakes up. */
  close (_wakePipe[1]);
  _wakePipe[0] = _wakePipe[1] = -1;
  @synchronized (_connections)
    {
      for (VEAgentConnection *connection in _connections)
        shutdown (connection->_socket, SHUT_RDWR);
    }
  /* Another VideoEdit may have taken the path since. */
  struct stat info;
  const char *path = [_socketPath fileSystemRepresentation];
  if (lstat (path, &info) == 0 && S_ISSOCK (info.st_mode)
      && info.st_dev == _socketDevice && info.st_ino == _socketNumber)
    unlink (path);
  _listener = -1;
}

#pragma mark - Connections, on threads of their own

- (void)acceptConnections:(NSArray<NSNumber *> *)descriptors
{
  int listener = [descriptors[0] intValue];
  int wake = [descriptors[1] intValue];
  BOOL open = YES;
  while (open)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      struct pollfd watched[2] = { { listener, POLLIN, 0 },
                                   { wake, POLLIN, 0 } };
      int n = poll (watched, 2, -1);
      if (n < 0)
        open = errno == EINTR;
      else if (watched[1].revents != 0
               || (watched[0].revents & (POLLERR | POLLHUP | POLLNVAL)))
        open = NO;
      else
        {
          int client = accept (listener, NULL, NULL);
          if (client >= 0)
            [self takeConnection: client];
          else if (errno == EMFILE || errno == ENFILE)
            [NSThread sleepForTimeInterval: 0.5];
        }
      [pool release];
    }
  close (listener);
  close (wake);
}

- (void)takeConnection:(int)fd
{
  fcntl (fd, F_SETFD, FD_CLOEXEC);
  if (VEUserAtOtherEnd (fd) != geteuid ())
    {
      close (fd);
      return;
    }
  struct timeval limit = { kWriteTimeout, 0 };
  setsockopt (fd, SOL_SOCKET, SO_SNDTIMEO, &limit, sizeof limit);

  VEAgentConnection *connection = [[VEAgentConnection new] autorelease];
  connection->_socket = fd;
  connection->_name = [[NSString alloc] initWithFormat: @"connection-%lu",
    (unsigned long) ++_connectionsTaken];
  connection->_lastUsed = VENow ();
  BOOL taken = NO;
  @synchronized (_connections)
    {
      if ([_connections count] >= kMaximumConnections)
        [self dropMostSilentConnection];
      taken = _running && [_connections count] < kMaximumConnections;
      if (taken)
        [_connections addObject: connection];
    }
  if (!taken)
    {
      VEWriteLine (fd, VEErrorAnswer (nil, VEAgentError (VEAgentErrorBusy,
        @"All connections are at work. Try again in a moment.")));
      close (fd);
      return;
    }
  [NSThread detachNewThreadSelector: @selector (serveConnection:)
                           toTarget: self
                         withObject: connection];
}

/* With the list locked. Its thread notices and closes the socket. */
- (void)dropMostSilentConnection
{
  VEAgentConnection *silent = nil;
  for (VEAgentConnection *connection in _connections)
    if (!connection->_working
        && (silent == nil || connection->_lastUsed < silent->_lastUsed))
      silent = connection;
  if (silent == nil)
    return;
  shutdown (silent->_socket, SHUT_RDWR);
  [_connections removeObject: silent];
}

- (void)connection:(VEAgentConnection *)connection isWorking:(BOOL)working
{
  @synchronized (_connections)
    {
      connection->_working = working;
      connection->_lastUsed = VENow ();
    }
}

- (void)serveConnection:(VEAgentConnection *)connection
{
  NSAutoreleasePool *outer = [NSAutoreleasePool new];
  NSMutableData *buffer = [NSMutableData data];
  BOOL open = YES;
  while (open)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      char chunk[16384];
      struct pollfd watched = { connection->_socket, POLLIN, 0 };
      int ready = poll (&watched, 1, (int) (_idleTime * 1000.0));
      if (ready < 0 && errno == EINTR)
        ready = -1;
      else if (ready <= 0)
        open = NO;
      else
        {
          ssize_t n = recv (connection->_socket, chunk, sizeof chunk, 0);
          if (n > 0)
            {
              [buffer appendBytes: chunk length: (NSUInteger) n];
              [self connection: connection isWorking: YES];
              open = [self answerLinesIn: buffer of: connection];
              [self connection: connection isWorking: NO];
            }
          else
            open = n < 0 && errno == EINTR;
        }
      [pool release];
    }
  @synchronized (_connections)
    {
      [_connections removeObject: connection];
      close (connection->_socket);
    }
  [outer release];
}

/* Answers every whole line and takes it out of the buffer; NO when the
 * connection is of no more use. */
- (BOOL)answerLinesIn:(NSMutableData *)buffer
                   of:(VEAgentConnection *)connection
{
  int fd = connection->_socket;
  for (;;)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      const char *bytes = [buffer bytes];
      const char *end = memchr (bytes, '\n', [buffer length]);
      NSUInteger length =
        end != NULL ? (NSUInteger) (end - bytes) : [buffer length];
      BOOL open = YES;
      if (length > _maximumRequestBytes)
        {
          VEWriteLine (fd, VEErrorAnswer (nil,
            VEAgentError (VEAgentErrorNoRequest,
              @"A request can have %lu bytes at most.",
              (unsigned long) _maximumRequestBytes)));
          open = NO;
        }
      else if (end != NULL)
        {
          NSString *line = [[[NSString alloc]
            initWithBytes: bytes
                   length: length
                 encoding: NSUTF8StringEncoding] autorelease];
          [buffer replaceBytesInRange: NSMakeRange (0, length + 1)
                            withBytes: NULL
                               length: 0];
          /* Not UTF-8 is nil, which is no JSON either. */
          if (line == nil || [[line stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceCharacterSet]] length] > 0)
            open = VEWriteLine (fd, [self answerToLine: line
                                              of: connection]);
        }
      [pool release];
      if (!open)
        return NO;
      if (end == NULL)
        return YES;
    }
}

- (NSDictionary *)answerToLine:(NSString *)line
                            of:(VEAgentConnection *)connection
{
  NSError *error = nil;
  id message = line == nil
    ? nil : VEAgentJSONObject (line, NULL);
  if (message == nil)
    return VEErrorAnswer (nil, VEAgentError (VEAgentErrorNoJSON,
      @"This is not JSON in UTF-8, one object for each line."));

  BOOL object = [message isKindOfClass: [NSDictionary class]];
  id identifier = object ? message[@"id"] : nil;
  id method = object ? message[@"method"] : nil;
  id params = object ? message[@"params"] : nil;
  id session = object ? message[@"session"] : nil;
  if (([identifier isKindOfClass: [NSNumber class]]
       || [identifier isKindOfClass: [NSString class]]) == NO)
    identifier = nil;
  /* Nobody would learn what a request without an id has done. */
  if (identifier == nil || ![method isKindOfClass: [NSString class]]
      || (params != nil && ![params isKindOfClass: [NSDictionary class]]))
    return VEErrorAnswer (identifier, VEAgentError (VEAgentErrorNoRequest,
      @"A request looks like this: {\"jsonrpc\":\"2.0\",\"id\":1,"
      @"\"method\":\"ping\",\"params\":{}}"));

  BOOL named = [session isKindOfClass: [NSString class]]
    && [session length] >= kShortestSession
    && [session length] <= kLongestSession;
  id result = [self resultOfMethod: method
                            params: params ?: @{}
                            client: named ? session : connection->_name
                             error: &error];
  if (result == nil)
    return VEErrorAnswer (identifier, error);
  return @{ @"jsonrpc": @"2.0", @"id": identifier, @"result": result };
}

- (id)resultOfMethod:(NSString *)method
              params:(NSDictionary *)params
              client:(NSString *)client
               error:(NSError **)error
{
  VEAgentRequest *request =
    [[[VEAgentRequest alloc] initWithMethod: method
                                     params: params] autorelease];
  request->_client = [client copy];
  /* Not while a dialog, a menu or a control has the mouse: those run the
   * loop in modes of their own. */
  [self performSelectorOnMainThread: @selector (takeRequest:)
                         withObject: request
                      waitUntilDone: NO
                              modes: @[ NSDefaultRunLoopMode ]];

  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: _patience];
  [request->_condition lock];
  while (request->_state == VERequestWaiting
         && [request->_condition waitUntilDate: limit])
    ;
  if (request->_state == VERequestWaiting)
    request->_state = VERequestWithdrawn;
  while (request->_state == VERequestRunning)
    [request->_condition wait];
  BOOL withdrawn = request->_state == VERequestWithdrawn;
  [request->_condition unlock];

  *error = withdrawn
    ? VEAgentError (VEAgentErrorBusy,
        @"VideoEdit is busy, probably because a dialog or a menu is open "
        @"there. Nothing was done. Ask the user to close it, or try again.")
    : [[request->_error retain] autorelease];
  return withdrawn ? nil : [[request->_result retain] autorelease];
}

#pragma mark - Requests, on the main thread

/* A request can spin the run loop, and the next one arrives inside it: that
 * one waits until the first is answered. */
- (void)takeRequest:(VEAgentRequest *)request
{
  [_queue addObject: request];
  if (_answering)
    return;
  _answering = YES;
  while ([_queue count] > 0)
    {
      VEAgentRequest *next = [[_queue[0] retain] autorelease];
      [_queue removeObjectAtIndex: 0];
      [self answerRequest: next];
    }
  _answering = NO;
}

- (void)answerRequest:(VEAgentRequest *)request
{
  [request->_condition lock];
  BOOL wanted = request->_state == VERequestWaiting;
  if (wanted)
    request->_state = VERequestRunning;
  [request->_condition unlock];
  if (!wanted)
    return;

  id result = nil;
  NSError *error = nil;
  if (!_running)
    error = VEAgentError (VEAgentErrorRefused,
                          @"The user has turned AI Agent Control off.");
  else
    {
      _currentClient = [request->_client copy];
      @try
        {
          result = [_delegate agentServer: self
                               callMethod: request->_method
                                   params: request->_params
                                    error: &error];
          /* Finds here, not on the thread of the connection, what cannot be
           * written as JSON. */
          if (result != nil)
            VEAgentJSONString (result);
        }
      @catch (NSException *exception)
        {
          NSLog (@"AI agent request %@: %@", request->_method, exception);
          result = nil;
          error = VEAgentError (VEAgentErrorInternal,
                                @"Internal error: %@", [exception reason]);
        }
    }
  [_currentClient release];
  _currentClient = nil;
  if (result == nil && error == nil)
    error = VEAgentError (VEAgentErrorInternal,
                          @"%@ gave no answer.", request->_method);

  [request->_condition lock];
  request->_result = [result retain];
  request->_error = [error retain];
  request->_state = VERequestAnswered;
  [request->_condition broadcast];
  [request->_condition unlock];
}

@end
