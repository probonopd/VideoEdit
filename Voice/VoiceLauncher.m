/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VoiceLauncher.h"

/* The toolkit tells the thread that started a program when it has ended. The
 * run loop of any thread can notice that end; when the starting thread is
 * over by then, the toolkit raises an exception in the one that noticed,
 * which can be the main thread. So all programs are started by one thread
 * that never ends. */
@implementation VoiceLauncher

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
          [thread setName: @"VoiceLauncher"];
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
      [_task launch];
    }
  @catch (NSException *exception)
    {
      _problem = [exception retain];
    }
}

+ (void)launch:(NSTask *)task
{
  VoiceLauncher *launcher = [[self new] autorelease];
  launcher->_task = task;
  [launcher performSelector: @selector(launch) onThread: [self thread]
                 withObject: nil waitUntilDone: YES];
  [[launcher->_problem autorelease] raise];
}

@end
