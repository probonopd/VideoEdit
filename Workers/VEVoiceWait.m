/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEVoiceWait.h"
#import "VEProject.h"
#import "VEVoiceCache.h"

@implementation VEVoiceWait
{
  VEProject *_project;
  void (^_progress)(double);
  void (^_completion)(NSError *);
  BOOL _isWaiting;
}

- (instancetype)initWithProject:(VEProject *)project
                       progress:(void (^)(double progress))progress
                     completion:(void (^)(NSError *error))completion
{
  self = [super init];
  if (self != nil)
    {
      _project = [project retain];
      _progress = [progress copy];
      _completion = [completion copy];
    }
  return self;
}

- (void)dealloc
{
  [self cancel];
  [_project release];
  [_progress release];
  [_completion release];
  [super dealloc];
}

- (void)start
{
  _isWaiting = YES;
  [[NSNotificationCenter defaultCenter]
    addObserver: self selector: @selector(lookLater)
           name: VEVoiceCacheDidChangeNotification object: nil];
  [self lookLater];
}

- (void)cancel
{
  if (!_isWaiting)
    return;
  _isWaiting = NO;
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  [[VEVoiceCache sharedCache] setRequests: nil forOwner: self];
}

/* The cache tells about its changes in the middle of them. */
- (void)lookLater
{
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  [self performSelector: @selector(look) withObject: nil afterDelay: 0.0
                inModes: @[ NSDefaultRunLoopMode, @"NSModalPanelRunLoopMode" ]];
}

/* The film may have changed while it was waited for. */
- (void)look
{
  VEVoiceCache *cache = [VEVoiceCache sharedCache];
  NSArray *requests = [VEVoiceRequest requestsOfProject: _project];
  [cache setRequests: requests forOwner: self];
  double sum = 0.0;
  NSUInteger ready = 0;
  NSError *failure = nil;
  for (VEVoiceRequest *request in requests)
    {
      VEVoiceState state = [cache stateOfRequest: request];
      sum += [cache progressOfRequest: request];
      if (state == VEVoiceStateReady)
        ready++;
      else if (state == VEVoiceStateFailed && failure == nil)
        failure = [NSError errorWithDomain: [[cache errorOfRequest: request] domain]
                                      code: [[cache errorOfRequest: request] code]
                                  userInfo: @{ NSLocalizedDescriptionKey:
          [NSString stringWithFormat:
            _(@"Enhance Voice did not work for %@. %@ Switch it off for the "
              @"clips that show this file, or remove the cause."),
            [request.sourcePath lastPathComponent],
            [[cache errorOfRequest: request] localizedDescription]] }];
    }
  if (failure == nil && ready < [requests count])
    {
      _progress(sum / [requests count]);
      return;
    }
  [[self retain] autorelease];
  void (^completion)(NSError *) = [[_completion retain] autorelease];
  [self cancel];
  completion(failure);
}

@end
