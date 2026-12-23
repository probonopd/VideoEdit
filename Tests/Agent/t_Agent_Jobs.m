/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Jobs: longer work that an assistant starts, asks for and cancels. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEAgentJobs.h"
#import "VEAgentSupport.h"
#import "VEAgentTestClient.h"

static NSString *
State (NSString *job)
{
  return [[VEAgentJobs sharedJobs] answerForJob: job][@"state"];
}

static void
WaitFor (NSString *job)
{
  for (int i = 0; i < 400 && ([State (job) isEqual: @"running"]
                              || [State (job) isEqual: @"cancelling"]); i++)
    VETestRun (0.01);
}

int
main (void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  VEAgentJobs *jobs = [VEAgentJobs sharedJobs];

  VEBackgroundTask *task = [VEBackgroundTask taskWithWorkBlock:
    ^(VEBackgroundTask *running) {
      [jobs setProgress: 0.5 ofTask: running];
      [NSThread sleepForTimeInterval: 0.2];
      running.result = @{ @"cuts": @[ @1.5 ] };
    }];
  NSString *job = [jobs startJobNamed: @"scan" task: task];
  PASS_EQUAL (State (job), @"running", "a job answers at once");
  VETestRun (0.1);
  PASS_EQUAL ([jobs answerForJob: job][@"progress"], @0.5, "its progress");
  WaitFor (job);
  PASS_EQUAL ([jobs answerForJob: job], (@{ @"job": job, @"name": @"scan",
    @"state": @"done", @"progress": @1, @"result": @{ @"cuts": @[ @1.5 ] }
  }), "its result");
  PASS (![jobs cancelJob: job], "what is over cannot be cancelled");
  [task release];

  task = [VEBackgroundTask taskWithWorkBlock: ^(VEBackgroundTask *running) {
    running.result = VEAgentError (VEAgentErrorOperation, @"No such file.");
  }];
  job = [jobs startJobNamed: @"scan" task: task];
  WaitFor (job);
  PASS ([State (job) isEqual: @"failed"]
          && [[jobs answerForJob: job][@"error"][@"message"]
               isEqual: @"No such file."], "a job that fails says why");
  [task release];

  task = [VEBackgroundTask taskWithWorkBlock: ^(VEBackgroundTask *running) {
    while (![running isCancelled])
      [NSThread sleepForTimeInterval: 0.01];
  }];
  job = [jobs startJobNamed: @"scan" task: task];
  PASS ([jobs cancelJob: job] && [State (job) isEqual: @"cancelling"],
        "a job is told to stop");
  WaitFor (job);
  PASS_EQUAL (State (job), @"cancelled", "and stops");
  [task release];

  __block int cancelled = 0;
  job = [jobs startJobNamed: @"export" cancel: ^{ cancelled++; }];
  [jobs setProgress: 0.25 ofJob: job];
  [jobs cancelJob: job];
  [jobs cancelJob: job];
  PASS (cancelled == 1, "a job that drives itself is told once");
  [jobs finishJob: job result: @{ @"path": @"/tmp/x" }];
  PASS_EQUAL (State (job), @"done", "what was ready first is a result");
  [jobs finishJob: job result: nil];
  PASS_EQUAL (State (job), @"done", "a job ends once");

  NSString *first = [jobs startJobNamed: @"still at work" cancel: ^{}];
  for (int i = 0; i < 40; i++)
    [jobs finishJob: [jobs startJobNamed: @"x" cancel: ^{}] result: @{}];
  PASS ([jobs answerForJob: job] == nil && State (first) != nil,
        "old results are forgotten, work that goes on is not");

  NSString *shown = [jobs startJobNamed: @"export" cancel: ^{}];
  [jobs showJob: shown title: @"Exporting x.mp4"];
  PASS ([jobs shownJob] == nil,
        "a short job does not flicker");
  VETestRun ([VEAgentJobs secondsBeforeShown] + 0.05);
  [jobs setProgress: 0.5 ofJob: shown];
  PASS_EQUAL ([jobs shownJob],
    (@{ @"job": shown, @"title": @"Exporting x.mp4", @"progress": @0.5,
        @"cancelling": @NO, @"more": @0 }), "a long one is shown");
  [jobs cancelJobByUser: shown];
  [jobs finishJob: shown result: nil];
  PASS ([State (shown) isEqual: @"cancelled"]
          && [[jobs answerForJob: shown][@"cancelledBy"] isEqual: @"user"]
          && [jobs shownJob] == nil,
        "the answer says that the user stopped it");

  __block int said = -1;
  NSString *asking = [jobs startJobNamed: @"import" cancel: ^{}];
  [jobs askInJob: asking question: @"May it?" explanation: @"Why"
            note: @"Waiting for the user" answer: ^(BOOL yes) { said = yes; }];
  PASS_EQUAL ([jobs shownJob], (@{ @"job": asking, @"title": @"May it?",
    @"explanation": @"Why" }), "a question is shown at once");
  PASS ([[jobs answerForJob: asking][@"waitingFor"] isEqual: @"user"]
          && [[jobs answerForJob: asking][@"waitingNote"]
               isEqual: @"Waiting for the user"],
        "the assistant is told what the job waits for");
  [jobs answerQuestionOfJob: asking allowed: YES];
  [jobs answerQuestionOfJob: asking allowed: NO];
  PASS (said == 1 && [jobs answerForJob: asking][@"waitingFor"] == nil
          && ![[jobs shownJob][@"title"] isEqual: @"May it?"],
        "one answer ends it");
  said = -1;
  [jobs askInJob: asking question: @"Again?" explanation: @"Why" note: @"w"
          answer: ^(BOOL yes) { said = yes; }];
  [jobs cancelJob: asking];
  [jobs answerQuestionOfJob: asking allowed: YES];
  PASS (said == -1 && [jobs shownJob][@"explanation"] == nil,
        "a job that is cancelled asks nothing more");
  [jobs finishJob: asking result: nil];
  PASS ([jobs answerForJob: @"job-9999"] == nil, "there is no such job");
  [arp release];
  return 0;
}
