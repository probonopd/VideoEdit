/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Base class for all import-pipeline background work. Everything runs on a
 * dedicated NSThread because dispatch/GCD is banned in this codebase; the
 * completion handler is always delivered on the main thread so callers can
 * touch UI and the shared model without locking (SPEC 37).
 *
 * Ownership rule: the work block must never touch UI or shared model state.
 * It produces immutable results and hands them back through -result. */

@class VEBackgroundTask;

typedef void (^VEBackgroundWorkBlock)(VEBackgroundTask *task);
typedef void (^VEBackgroundCompletionBlock)(VEBackgroundTask *task);

@interface VEBackgroundTask : NSObject

/* The work to run on the background thread. */
@property (nonatomic, copy, readonly) VEBackgroundWorkBlock workBlock;

/* Whatever the work block produced; delivered together with the
 * completion call on the main thread. */
@property (nonatomic, strong) id result;

/* Called once on the main thread after the work block returns. */
@property (nonatomic, copy) VEBackgroundCompletionBlock completionHandler;

+ (instancetype)taskWithWorkBlock:(VEBackgroundWorkBlock)work;

/* Spawns the thread; NO when the task already started. */
- (BOOL)start;

/* Cooperative cancellation: sets a flag that long-running work polls. */
- (void)cancel;
- (BOOL)isCancelled;

@end

/* Several threads that share out a list of things to do: each takes the
 * next one that nobody has begun. For work that mostly waits for helper
 * programs, where one thread would leave the other processor cores idle. */
@interface VEWorkGang : NSObject

/* As many threads as suit work that runs beside the interface and a film
 * that may be playing: one core is left to those when there are more than
 * two, and more than four helpers at once only fight over the disk. */
+ (NSUInteger)workerCountForProcessors:(NSUInteger)processors;
+ (NSUInteger)workerCount;

/* The work block gets the index of an item and runs on one of the
 * threads; items are begun in order. The done block runs once on the main
 * thread when every thread has finished. */
- (instancetype)initWithItemCount:(NSUInteger)items
                          workers:(NSUInteger)workers
                             work:(void (^)(NSUInteger index))work
                             done:(void (^)(void))done;

- (void)start;

/* Items that were not begun are left out; done still runs. */
- (void)cancel;

@end
