/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEVoicePreparation.h"

#import "InspectorController.h"
#import "TimelineController.h"
#import "VECommandStack.h"
#import "VEVoiceCache.h"
#import "VideoDocument.h"

@implementation VEVoicePreparation
{
  VideoDocument *_document;   // not retained
  /* What the film needs and what of it was there when last looked. */
  NSArray<VEVoiceRequest *> *_requests;
  NSArray<VEVoiceRequest *> *_ready;
}

- (instancetype)initWithDocument:(VideoDocument *)document
{
  self = [super init];
  if (self != nil)
    {
      _document = document;
      NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
      [center addObserver: self
                 selector: @selector(commandStackDidChange:)
                     name: VECommandStackDidChangeNotification
                   object: document.commandStack];
      [center addObserver: self
                 selector: @selector(voicesDidChange:)
                     name: VEVoiceCacheDidChangeNotification
                   object: nil];
    }
  return self;
}

- (void)dealloc
{
  [self stop];
  [_requests release];
  [_ready release];
  [super dealloc];
}

- (NSArray<VEVoiceRequest *> *)readyRequests
{
  NSMutableArray *ready = [NSMutableArray array];
  for (VEVoiceRequest *request in _requests)
    if ([[VEVoiceCache sharedCache] pathOfRequest: request] != nil)
      [ready addObject: request];
  return ready;
}

- (void)update
{
  if (_document == nil)
    return;
  ASSIGN(_requests, [VEVoiceRequest requestsOfProject: _document.project]);
  /* Whoever changed the film shows it anew, with what is ready now. */
  ASSIGN(_ready, [self readyRequests]);
  if ([_requests count] > 0)
    [[VEVoiceCache sharedCache] setRequests: _requests forOwner: self];
  else
    [[VEVoiceCache sharedCache] setRequests: nil forOwner: self];
}

- (void)stop
{
  if (_document == nil)
    return;
  _document = nil;
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [[VEVoiceCache sharedCache] setRequests: nil forOwner: self];
}

- (void)commandStackDidChange:(NSNotification *)notification
{
  (void)notification;
  [self update];
}

- (void)voicesDidChange:(NSNotification *)notification
{
  (void)notification;
  if ([_requests count] == 0)
    return;
  NSArray *ready = [self readyRequests];
  if (![ready isEqualToArray: _ready])
    {
      ASSIGN(_ready, ready);
      [_document.timelineController syncEngineWithTimeline];
    }
  [_document.inspectorController voiceDidChange];
}

@end
