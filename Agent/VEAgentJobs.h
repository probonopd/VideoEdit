/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEBackgroundTask.h"

/* Work for an assistant that takes longer than a moment. The request that
 * starts it is answered at once with -answerForJob:, and the assistant asks
 * for the rest with the method "job". Main thread only, except where noted.
 *
 * A job must not hold on to a document: the user can close it meanwhile. A
 * job that needs it again at its end looks it up again by its id. */
@interface VEAgentJobs : NSObject

+ (instancetype)sharedJobs;

/* Starts the task. The block runs on a thread of its own and sets
 * task.result to an answer that can be written as JSON, or to an NSError. It
 * must look at -isCancelled often. The task's completionHandler belongs to
 * this class. */
- (NSString *)startJobNamed:(NSString *)name task:(VEBackgroundTask *)task;

/* A job that drives itself and ends with -finishJob:result:, also after it
 * was cancelled. */
- (NSString *)startJobNamed:(NSString *)name cancel:(void (^)(void))cancel;

/* From 0 to 1. */
- (void)setProgress:(double)progress ofJob:(NSString *)jobID;
/* The same from inside the block of a task, on any thread. */
- (void)setProgress:(double)progress ofTask:(VEBackgroundTask *)task;

- (void)finishJob:(NSString *)jobID result:(id)resultOrError;

/* { "job", "name", "state": running, cancelling, done, failed or cancelled,
 *   "progress", and at the end "result" or "error" }; nil when there is no
 * such job. The last finished jobs are kept. */
- (NSDictionary *)answerForJob:(NSString *)jobID;
/* NO when there is no such job or it is over. */
- (BOOL)cancelJob:(NSString *)jobID;
- (void)cancelAllJobs;

@end
