/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentJobs.h"
#import "VEAgentSupport.h"

/* An assistant may ask for the result of a job some time after it ended. */
static const NSUInteger kFinishedJobsKept = 32;

@interface VEAgentJob : NSObject
{
@public
  NSString *_identifier;
  NSString *_name;
  NSString *_state;
  double _progress;
  VEBackgroundTask *_task;
  void (^_cancel)(void);
  id _result;
}
@end

@implementation VEAgentJob

- (void)dealloc
{
  [_identifier release];
  [_name release];
  [_state release];
  [_task release];
  [_cancel release];
  [_result release];
  [super dealloc];
}

- (void)setState:(NSString *)state
{
  [_state autorelease];
  _state = [state copy];
}

- (BOOL)isOver
{
  return ![_state isEqualToString: @"running"]
    && ![_state isEqualToString: @"cancelling"];
}

@end

@implementation VEAgentJobs
{
  NSMutableArray<VEAgentJob *> *_jobs;   /* the oldest first */
  NSUInteger _lastNumber;
}

+ (instancetype)sharedJobs
{
  static VEAgentJobs *shared = nil;
  if (shared == nil)
    shared = [[VEAgentJobs alloc] init];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    _jobs = [NSMutableArray new];
  return self;
}

- (void)dealloc
{
  [_jobs release];
  [super dealloc];
}

- (VEAgentJob *)jobWithID:(NSString *)jobID
{
  for (VEAgentJob *job in _jobs)
    if ([job->_identifier isEqual: jobID])
      return job;
  return nil;
}

- (VEAgentJob *)addJobNamed:(NSString *)name
{
  VEAgentJob *job = [[VEAgentJob new] autorelease];
  job->_identifier =
    [[NSString alloc] initWithFormat: @"job-%lu",
                      (unsigned long) ++_lastNumber];
  job->_name = [name copy];
  [job setState: @"running"];
  [_jobs addObject: job];
  return job;
}

- (NSString *)startJobNamed:(NSString *)name task:(VEBackgroundTask *)task
{
  VEAgentJob *job = [self addJobNamed: name];
  NSString *identifier = job->_identifier;
  job->_task = [task retain];
  task.completionHandler = ^(VEBackgroundTask *finished) {
    [self finishJob: identifier result: finished.result];
  };
  [task start];
  return identifier;
}

- (NSString *)startJobNamed:(NSString *)name cancel:(void (^)(void))cancel
{
  VEAgentJob *job = [self addJobNamed: name];
  job->_cancel = [cancel copy];
  return job->_identifier;
}

- (void)setProgress:(double)progress ofJob:(NSString *)jobID
{
  VEAgentJob *job = [self jobWithID: jobID];
  if (job != nil && ![job isOver])
    job->_progress = MAX (0.0, MIN (1.0, progress));
}

- (void)setProgress:(double)progress ofTask:(VEBackgroundTask *)task
{
  if (![NSThread isMainThread])
    {
      [self performSelectorOnMainThread: @selector (takeProgress:)
                             withObject: @[ task, @(progress) ]
                          waitUntilDone: NO];
      return;
    }
  [self takeProgress: @[ task, @(progress) ]];
}

- (void)takeProgress:(NSArray *)taskAndProgress
{
  for (VEAgentJob *job in _jobs)
    if (job->_task == taskAndProgress[0])
      [self setProgress: [taskAndProgress[1] doubleValue]
                  ofJob: job->_identifier];
}

- (void)finishJob:(NSString *)jobID result:(id)resultOrError
{
  VEAgentJob *job = [self jobWithID: jobID];
  if (job == nil || [job isOver])
    return;
  BOOL failed = resultOrError == nil
    || [resultOrError isKindOfClass: [NSError class]];
  BOOL cancelled = [job->_state isEqualToString: @"cancelling"];
  /* What was finished before the request to stop arrived is a result. */
  if (failed && cancelled)
    [job setState: @"cancelled"];
  else if (failed)
    {
      job->_result = [(resultOrError ?: VEAgentError (VEAgentErrorOperation,
        @"%@ ended without a result.", job->_name)) retain];
      [job setState: @"failed"];
    }
  else
    {
      job->_result = [resultOrError retain];
      job->_progress = 1.0;
      [job setState: @"done"];
    }
  /* Blocks may hold on to much; the task keeps its work block, so it goes
   * as a whole once it has returned from the call that led here. */
  [job->_task autorelease];
  job->_task = nil;
  [job->_cancel autorelease];
  job->_cancel = nil;
  [self forgetOldJobs];
}

- (void)forgetOldJobs
{
  NSUInteger finished = 0;
  for (NSUInteger i = [_jobs count]; i-- > 0;)
    if ([_jobs[i] isOver] && ++finished > kFinishedJobsKept)
      [_jobs removeObjectAtIndex: i];
}

- (NSDictionary *)answerForJob:(NSString *)jobID
{
  VEAgentJob *job = [self jobWithID: jobID];
  if (job == nil)
    return nil;
  NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"job": job->_identifier, @"name": job->_name, @"state": job->_state,
       @"progress": VEAgentRounded (job->_progress, 3) }];
  if ([job->_result isKindOfClass: [NSError class]])
    answer[@"error"] = @{ @"code": @([job->_result code]),
                          @"message": [job->_result localizedDescription] };
  else if (job->_result != nil)
    answer[@"result"] = job->_result;
  return answer;
}

- (BOOL)cancelJob:(NSString *)jobID
{
  VEAgentJob *job = [self jobWithID: jobID];
  if (job == nil || [job isOver])
    return NO;
  if ([job->_state isEqualToString: @"cancelling"])
    return YES;
  [job setState: @"cancelling"];
  [job->_task cancel];
  /* It may finish the job, which lets go of the block. */
  void (^cancel)(void) = [[job->_cancel retain] autorelease];
  if (cancel != nil)
    cancel ();
  return YES;
}

- (void)cancelAllJobs
{
  for (VEAgentJob *job in [NSArray arrayWithArray: _jobs])
    [self cancelJob: job->_identifier];
}

@end
