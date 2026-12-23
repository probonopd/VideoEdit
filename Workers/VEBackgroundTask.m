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

@implementation VEWorkGang
{
  NSUInteger _itemCount;
  NSUInteger _workers;
  void (^_work)(NSUInteger);
  void (^_done)(void);
  /* For what follows. */
  NSLock *_lock;
  NSUInteger _next;
  NSUInteger _running;
  BOOL _cancelled;
}

+ (NSUInteger)workerCountForProcessors:(NSUInteger)processors
{
  if (processors <= 2)
    return MAX(processors, (NSUInteger)1);
  return MIN(processors - 1, (NSUInteger)4);
}

+ (NSUInteger)workerCount
{
  return [self workerCountForProcessors:
    [[NSProcessInfo processInfo] activeProcessorCount]];
}

- (instancetype)initWithItemCount:(NSUInteger)items
                          workers:(NSUInteger)workers
                             work:(void (^)(NSUInteger))work
                             done:(void (^)(void))done
{
  self = [super init];
  if (self != nil)
    {
      _itemCount = items;
      _workers = MAX((NSUInteger)1, MIN(workers, items));
      _work = [work copy];
      _done = [done copy];
      _lock = [NSLock new];
    }
  return self;
}

- (void)dealloc
{
  [_work release];
  [_done release];
  [_lock release];
  [super dealloc];
}

- (void)start
{
  [_lock lock];
  _running = _workers;
  [_lock unlock];
  /* Each thread holds the gang until it ends. */
  for (NSUInteger i = 0; i < _workers; i++)
    [NSThread detachNewThreadSelector: @selector(runOnThread)
                             toTarget: self
                           withObject: nil];
}

- (void)cancel
{
  [_lock lock];
  _cancelled = YES;
  [_lock unlock];
}

- (void)runOnThread
{
  signal(SIGPIPE, SIG_IGN);
  for (;;)
    {
      [_lock lock];
      NSUInteger index = _cancelled || _next >= _itemCount
        ? NSNotFound : _next++;
      [_lock unlock];
      if (index == NSNotFound)
        break;
      /* A helper's pipes are only closed with the pool. */
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      _work(index);
      [pool release];
    }
  [_lock lock];
  BOOL last = --_running == 0;
  [_lock unlock];
  if (last)
    [self performSelectorOnMainThread: @selector(deliverDone)
                           withObject: nil
                        waitUntilDone: NO];
}

/* Main thread. */
- (void)deliverDone
{
  if (_done != nil)
    _done();
}

@end
