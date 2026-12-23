/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentJobs.h"
#import "VEAgentSupport.h"

#include <time.h>

NSString * const VEAgentJobsDidChangeNotification =
  @"VEAgentJobsDidChangeNotification";

/* An assistant may ask for the result of a job some time after it ended. */
static const NSUInteger kFinishedJobsKept = 32;

/* Not -systemUptime, which counts whole seconds. */
static NSTimeInterval
VENow (void)
{
  struct timespec now;
  clock_gettime (CLOCK_MONOTONIC, &now);
  return now.tv_sec + now.tv_nsec / 1e9;
}

@interface VEAgentJob : NSObject
{
@public
  NSString *_identifier;
  NSString *_name;
  NSString *_state;
  /* What the user sees; nil when it is not shown. */
  NSString *_title;
  NSTimeInterval _started;
  BOOL _cancelledByUser;
  double _progress;
  VEBackgroundTask *_task;
  void (^_cancel)(void);
  id _result;
  /* While the user is asked. */
  NSString *_question;
  NSString *_explanation;
  NSString *_note;
  void (^_answer)(BOOL);
}
@end

@implementation VEAgentJob

- (void)dealloc
{
  [_identifier release];
  [_name release];
  [_state release];
  [_title release];
  [_task release];
  [_cancel release];
  [_result release];
  [self forgetQuestion];
  [super dealloc];
}

- (void)forgetQuestion
{
  [_question autorelease];
  _question = nil;
  [_explanation autorelease];
  _explanation = nil;
  [_note autorelease];
  _note = nil;
  [_answer autorelease];
  _answer = nil;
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
  job->_started = VENow ();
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

#pragma mark - What the user sees

- (void)announceChange
{
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VEAgentJobsDidChangeNotification object: self];
}

- (void)showJob:(NSString *)jobID title:(NSString *)title
{
  VEAgentJob *job = [self jobWithID: jobID];
  if (job == nil || [job isOver])
    return;
  [job->_title autorelease];
  job->_title = [title copy];
  [self announceChange];
}

+ (NSTimeInterval)secondsBeforeShown
{
  return 0.5;
}

- (void)askInJob:(NSString *)jobID
        question:(NSString *)question
     explanation:(NSString *)explanation
            note:(NSString *)note
          answer:(void (^)(BOOL allowed))answer
{
  VEAgentJob *job = [self jobWithID: jobID];
  if (job == nil || ![job->_state isEqualToString: @"running"])
    return;
  [job forgetQuestion];
  job->_question = [question copy];
  job->_explanation = [explanation copy];
  job->_note = [note copy];
  job->_answer = [answer copy];
  [self announceChange];
}

- (void)answerQuestionOfJob:(NSString *)jobID allowed:(BOOL)allowed
{
  VEAgentJob *job = [self jobWithID: jobID];
  if (job->_question == nil)
    return;
  void (^answer)(BOOL) = [[job->_answer retain] autorelease];
  [[job retain] autorelease];
  [job forgetQuestion];
  answer (allowed);
  [self announceChange];
}

- (NSDictionary *)shownJob
{
  for (VEAgentJob *job in _jobs)
    if (job->_question != nil)
      return @{ @"job": job->_identifier, @"title": job->_question,
                @"explanation": job->_explanation };
  NSTimeInterval latest = VENow ()
    - [VEAgentJobs secondsBeforeShown];
  VEAgentJob *first = nil;
  NSUInteger count = 0;
  for (VEAgentJob *job in _jobs)
    if (![job isOver] && job->_title != nil && job->_started <= latest)
      {
        if (first == nil)
          first = job;
        count++;
      }
  if (first == nil)
    return nil;
  return @{ @"job": first->_identifier, @"title": first->_title,
            @"progress": @(first->_progress),
            @"cancelling":
              @([first->_state isEqualToString: @"cancelling"]),
            @"more": @(count - 1) };
}

#pragma mark - Progress and end

- (void)setProgress:(double)progress ofJob:(NSString *)jobID
{
  VEAgentJob *job = [self jobWithID: jobID];
  if (job != nil && ![job isOver])
    {
      job->_progress = MAX (0.0, MIN (1.0, progress));
      [self announceChange];
    }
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
    {
      if (job->_cancelledByUser)
        job->_result = [VEAgentError (VEAgentErrorRefused,
          @"The user stopped this. Do not start it again unless they ask "
          @"for it.") retain];
      [job setState: @"cancelled"];
    }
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
  [[job retain] autorelease];
  [self forgetOldJobs];
  [job forgetQuestion];
  [self announceChange];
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
  if (job->_question != nil)
    {
      answer[@"waitingFor"] = @"user";
      answer[@"waitingNote"] = job->_note;
    }
  if ([job->_state isEqualToString: @"cancelled"])
    answer[@"cancelledBy"] = job->_cancelledByUser ? @"user" : @"assistant";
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
  [job forgetQuestion];
  [self announceChange];
  [job->_task cancel];
  /* It may finish the job, which lets go of the block. */
  void (^cancel)(void) = [[job->_cancel retain] autorelease];
  if (cancel != nil)
    cancel ();
  return YES;
}

- (BOOL)cancelJobByUser:(NSString *)jobID
{
  VEAgentJob *job = [self jobWithID: jobID];
  if (job == nil || [job isOver])
    return NO;
  job->_cancelledByUser = YES;
  return [self cancelJob: jobID];
}

- (void)cancelAllJobs
{
  for (VEAgentJob *job in [NSArray arrayWithArray: _jobs])
    [self cancelJobByUser: job->_identifier];
}

@end
