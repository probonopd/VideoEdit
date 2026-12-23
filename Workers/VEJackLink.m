/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEJackLink.h"
#import "VEBuildOptions.h"

#if VE_JACK
#import <SoundBackend/JackSupport.h>
#endif

#include <stdlib.h>
#include <unistd.h>

static NSString * const kMicrophoneClient = @"VideoEdit-microphone-";
static NSString * const kSpeakersClient = @"VideoEdit-speakers-";

@implementation VEJackLink
{
  NSArray<NSString *> *_clients;
  NSLock *_lock;
  BOOL _stopped;
}

+ (BOOL)isBuiltIn
{
  return VE_JACK ? YES : NO;
}

#if VE_JACK
/* libjack's own programs follow this variable, the probe has to as well. */
+ (JackConnection *)connection
{
  const char *name = getenv("JACK_DEFAULT_SERVER");
  return [JackSupport runningServerNamed:
                        name != NULL ? [NSString stringWithUTF8String: name]
                                     : nil];
}

+ (BOOL)serverHasPhysicalPort:(NSString *)direction
{
  JackConnection *connection = [self connection];
  BOOL found = NO;
  for (NSDictionary *port in [connection allPorts])
    if ([port[@"isPhysical"] boolValue] && [port[direction] boolValue])
      found = YES;
  [connection close];
  return found;
}
#else
+ (BOOL)serverHasPhysicalPort:(NSString *)direction
{
  (void)direction;
  return NO;
}
#endif

/* Seen from JACK, a speaker takes sound in and a microphone puts it out. */
+ (BOOL)canPlay
{
  return [self serverHasPhysicalPort: @"isInput"];
}

+ (BOOL)canRecord
{
  return [self serverHasPhysicalPort: @"isOutput"];
}

+ (NSArray<NSString *> *)inputArgumentsForRole:(VEJackRole)role
{
  static int number = 0;
  int own = __sync_add_and_fetch(&number, 1);
  NSString *client = [NSString stringWithFormat: @"%@%d-%d",
    role == VEJackSpeakers ? kSpeakersClient : kMicrophoneClient,
    (int)getpid(), own];
  return @[ @"-f", @"jack", @"-channels", @"2", @"-i", client ];
}

/* A server that ends after it was asked must not be started again by FFmpeg:
 * whether JACK runs is the user's choice. */
+ (NSDictionary<NSString *, NSString *> *)environment
{
  NSMutableDictionary *environment = [[[[NSProcessInfo processInfo]
    environment] mutableCopy] autorelease];
  environment[@"JACK_NO_START_SERVER"] = @"1";
  return environment;
}

+ (VEJackLink *)linkForArguments:(NSArray<NSString *> *)arguments
{
  NSMutableArray<NSString *> *clients = [NSMutableArray array];
  for (NSString *argument in arguments)
    if ([argument hasPrefix: kMicrophoneClient]
        || [argument hasPrefix: kSpeakersClient])
      [clients addObject: argument];
  if ([clients count] == 0)
    return nil;
  VEJackLink *link = [[[self alloc] init] autorelease];
  link->_clients = [clients copy];
  link->_lock = [NSLock new];
  return link;
}

- (void)dealloc
{
  [_clients release];
  [_lock release];
  [super dealloc];
}

+ (NSArray<NSArray<NSString *> *> *)connectionsForClient:(NSString *)client
                                                    role:(VEJackRole)role
                                                   ports:(NSArray *)ports
{
  NSMutableArray<NSString *> *inputs = [NSMutableArray array];
  NSMutableArray<NSArray<NSString *> *> *sources = [NSMutableArray array];
  for (NSDictionary *port in ports)
    {
      BOOL physical = [port[@"isPhysical"] boolValue];
      if ([port[@"client"] isEqualToString: client]
          && [port[@"isInput"] boolValue])
        [inputs addObject: port[@"name"]];
      else if (role == VEJackMicrophone && physical
               && [port[@"isOutput"] boolValue])
        [sources addObject: @[ port[@"name"] ]];
      else if (role == VEJackSpeakers && physical
               && [port[@"isInput"] boolValue])
        [sources addObject: port[@"connections"]];
    }
  NSMutableArray<NSArray<NSString *> *> *wanted = [NSMutableArray array];
  if ([inputs count] == 0)
    return wanted;
  /* Left and right are the first two; a single microphone goes to both, or
   * it would be heard on one side only. */
  for (NSUInteger i = 0; i < [inputs count] && [sources count] > 0; i++)
    for (NSString *source in sources[MIN(i, [sources count] - 1)])
      [wanted addObject: @[ source, inputs[i] ]];
  return wanted;
}

- (void)start
{
  [NSThread detachNewThreadSelector: @selector(keepConnected)
                           toTarget: self
                         withObject: nil];
}

- (void)stop
{
  [_lock lock];
  _stopped = YES;
  [_lock unlock];
}

- (BOOL)isStopped
{
  [_lock lock];
  BOOL stopped = _stopped;
  [_lock unlock];
  return stopped;
}

/* FFmpeg's ports appear a moment after its launch, and a program that starts
 * to play during the recording has to be heard too, so this goes on. */
- (void)keepConnected
{
#if VE_JACK
  NSAutoreleasePool *outer = [NSAutoreleasePool new];
  JackConnection *connection = [VEJackLink connection];
  NSMutableSet *made = [NSMutableSet set];
  while (connection != nil && ![self isStopped])
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      NSArray *ports = [connection allPorts];
      NSMutableSet *present = [NSMutableSet set];
      for (NSString *client in _clients)
        for (NSArray<NSString *> *pair in
               [VEJackLink connectionsForClient: client
                 role: [client hasPrefix: kSpeakersClient]
                         ? VEJackSpeakers : VEJackMicrophone
                ports: ports])
          {
            [present addObject: pair];
            if (![made containsObject: pair]
                && [connection connect: pair[0] to: pair[1]])
              [made addObject: pair];
          }
      /* A program that comes back gets the same port names. */
      [made intersectSet: present];
      [pool release];
      usleep(100000);
    }
  [connection close];
  [outer release];
#endif
}

@end
