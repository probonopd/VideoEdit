/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentOpening.h"
#import "VEAgentControllerPrivate.h"
#import "VEAgentFolders.h"
#import "VEAgentJobs.h"
#import "VEAgentSupport.h"

static const NSTimeInterval kLookForWindowAfter = 0.5;

@implementation VEAgentOpening
{
  NSString *_path;
  NSString *_client;
  NSString *_job;
}

+ (NSError *)refusalOfFile:(NSString *)path
{
  return VEAgentError (VEAgentErrorRefused,
    @"The user does not allow you to open projects from the folder of %@. Do "
    @"not try again. If they want it after all, they can open it with "
    @"File > Open....", path);
}

+ (NSError *)nobodyToAsk
{
  return VEAgentError (VEAgentErrorRefused,
    @"No window is open in which the user could be asked whether you may "
    @"use this folder. Tell them to open the project with File > Open....");
}

+ (NSString *)startWithPath:(NSString *)path error:(NSError **)error
{
  if ([[[VEAgentController sharedController] films] count] == 0)
    {
      if (error != NULL)
        *error = [self nobodyToAsk];
      return nil;
    }
  VEAgentOpening *opening =
    [[[self alloc] initWithPath: path] autorelease];
  return [opening start];
}

- (instancetype)initWithPath:(NSString *)path
{
  self = [super init];
  if (self != nil)
    {
      _path = [path copy];
      _client = [[[VEAgentController sharedController] currentClient] copy];
    }
  return self;
}

- (void)dealloc
{
  [_path release];
  [_client release];
  [_job release];
  [super dealloc];
}

- (NSString *)start
{
  /* The job lets go of the block, and with it of self, when it is over. */
  _job = [[[VEAgentJobs sharedJobs] startJobNamed: @"Open Project" cancel: ^{
    [self finish: nil];
  }] copy];
  [self ask];
  return _job;
}

- (void)finish:(id)resultOrError
{
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  [[VEAgentJobs sharedJobs] finishJob: _job result: resultOrError];
}

- (void)ask
{
  NSString *explanation =
    _(@"An AI agent wants to open a project of the folder %@. The provider "
      @"of the AI then learns what the assistant reads of that film, such as "
      @"names and texts. Your answer holds for all files of that folder, "
      @"until you switch the AI agent off.");
  [[VEAgentFolders sharedFolders] askAboutFile: _path
                                         inJob: _job
                                        client: _client
                                   explanation: explanation
                                        answer: ^{
      [NSObject cancelPreviousPerformRequestsWithTarget: self];
      /* Not inside the click. The timer is that of the default mode: no
       * window comes up behind a dialog or while the user drags. */
      [self performSelector: @selector (openOrAsk) withObject: nil
                 afterDelay: 0.0];
    }];
  [self performSelector: @selector (lookForWindow) withObject: nil
             afterDelay: kLookForWindowAfter];
}

/* A link can lead to another folder by now, so all of it is looked at
 * again. */
- (void)openOrAsk
{
  VEAgentController *agent = [VEAgentController sharedController];
  NSNumber *allowed = [agent mayOpenFile: _path client: _client];
  if (allowed == nil)
    {
      [self ask];
      return;
    }
  NSError *problem = nil;
  id film = [allowed boolValue]
    ? [agent readFilmAtPath: _path error: &problem] : nil;
  if (film == nil && problem == nil)
    problem = [VEAgentOpening refusalOfFile: _path];
  [self finish: film ?: problem];
}

/* The question is in the windows; with the last one nobody can answer it. */
- (void)lookForWindow
{
  if ([[[VEAgentController sharedController] films] count] == 0)
    [self finish: [VEAgentOpening nobodyToAsk]];
  else
    [self performSelector: @selector (lookForWindow) withObject: nil
               afterDelay: kLookForWindowAfter];
}

@end
