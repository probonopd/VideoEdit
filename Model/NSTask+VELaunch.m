/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NSTask+VELaunch.h"

#include <unistd.h>

static NSUInteger launchCount = 0;

/* Numbers are written with a point in every file and argument these programs
 * get. melt goes by the user's language when it sets up some of its filters,
 * and where 1.5 is written 1,5 it lost tracks of the sound. Letters
 * stay as they are, for the names of files. */
static NSString * const kScript =
  @"[ -z \"$LC_ALL\" ] || { LC_CTYPE=$LC_ALL; export LC_CTYPE; }; "
  @"unset LC_ALL; LC_NUMERIC=C; export LC_NUMERIC; "
  @"IFS= read -r go && exec \"$0\" \"$@\"";

/* The toolkit tells the thread that started a program when it has ended. The
 * run loop of any thread can notice that end; when the starting thread is
 * over by then, the toolkit raises an exception in the one that noticed,
 * which can be the main thread. So all programs are started by one thread
 * that never ends. */
@interface VELauncher : NSObject
{
@public
  NSTask *task;
  NSException *problem;
}
+ (void)launch:(NSTask *)task;
@end

@implementation VELauncher

+ (void)keepRunning:(NSConditionLock *)ready
{
  NSAutoreleasePool *outer = [NSAutoreleasePool new];
  /* Without anything to wait for a run loop returns at once. */
  [[NSRunLoop currentRunLoop] addPort: [NSPort port]
                              forMode: NSDefaultRunLoopMode];
  [ready lock];
  [ready unlockWithCondition: 1];
  for (;;)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                               beforeDate: [NSDate distantFuture]];
      [pool release];
    }
  [outer release];
}

+ (NSThread *)thread
{
  static NSThread *thread = nil;
  @synchronized (self)
    {
      if (thread == nil)
        {
          NSConditionLock *ready =
            [[[NSConditionLock alloc] initWithCondition: 0] autorelease];
          thread = [[NSThread alloc] initWithTarget: self
                                           selector: @selector(keepRunning:)
                                             object: ready];
          [thread setName: @"VELauncher"];
          [thread start];
          [ready lockWhenCondition: 1];
          [ready unlock];
        }
    }
  return thread;
}

- (void)launch
{
  @try
    {
      [task launch];
    }
  @catch (NSException *exception)
    {
      problem = [exception retain];
    }
}

+ (void)launch:(NSTask *)task
{
  VELauncher *launcher = [[self new] autorelease];
  launcher->task = task;
  [launcher performSelector: @selector(launch) onThread: [self thread]
                 withObject: nil waitUntilDone: YES];
  [[launcher->problem autorelease] raise];
}

@end

@implementation NSTask (VELaunch)

+ (NSUInteger)registeredLaunchCount
{
  return __sync_fetch_and_add(&launchCount, 0);
}

- (void)launchRegistered
{
  NSString *program = [self launchPath];
  if (![[NSFileManager defaultManager] isExecutableFileAtPath: program])
    [NSException raise: NSInvalidArgumentException
                format: @"There is no program %@", program];

  /* The shell waits for a line on its input and then becomes the program,
   * in the same process. The line is written after -launch has entered the
   * process into the list. */
  id given = [self standardInput];
  NSPipe *input = [given isKindOfClass: [NSPipe class]] ? given
    : [NSPipe pipe];
  [self setStandardInput: input];
  [self setLaunchPath: @"/bin/sh"];
  [self setArguments:
    [@[ @"-c", kScript, program ]
      arrayByAddingObjectsFromArray: [self arguments] ?: @[]]];
  [VELauncher launch: self];
  __sync_fetch_and_add(&launchCount, 1);
  [[input fileHandleForWriting] writeData:
    [@"\n" dataUsingEncoding: NSASCIIStringEncoding]];
  if (input != given)
    [[input fileHandleForWriting] closeFile];
}

- (void)waitForExit
{
  while ([self isRunning])
    usleep(2000);
}

@end
