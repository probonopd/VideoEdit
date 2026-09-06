/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEBackgroundTask.h"

@implementation VEBackgroundTask
{
  BOOL _started;
  /* Guarded by a lock because cancel comes from the main thread while the
   * work runs elsewhere. */
  NSLock *_flagLock;
  BOOL _cancelled;
}

+ (instancetype)taskWithWorkBlock:(VEBackgroundWorkBlock)work
{
  VEBackgroundTask *task = [self new];
  if (task)
    {
      task->_workBlock = [work copy];
    }
  return task;
}

- (instancetype)init
{
  self = [super init];
  if (self)
    {
      _flagLock = [NSLock new];
    }
  return self;
}

- (BOOL)start
{
  @synchronized (self)
    {
      if (_started)
        return NO;
      _started = YES;
    }

  if (!_workBlock)
    return NO;

  [NSThread detachNewThreadSelector: @selector(runOnThread)
                           toTarget: self
                         withObject: nil];
  return YES;
}

/* Runs on the detached thread. */
- (void)runOnThread
{
  signal(SIGPIPE, SIG_IGN);
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  if (_workBlock)
    _workBlock(self);

  if (_completionHandler)
    [self performSelectorOnMainThread: @selector(deliverCompletion)
                           withObject: nil
                        waitUntilDone: NO];

  [pool release];
}

/* Runs on the main thread. */
- (void)deliverCompletion
{
  if (_completionHandler)
    _completionHandler(self);
}

- (void)cancel
{
  [_flagLock lock];
  _cancelled = YES;
  [_flagLock unlock];
}

- (BOOL)isCancelled
{
  [_flagLock lock];
  BOOL value = _cancelled;
  [_flagLock unlock];
  return value;
}

@end
