/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEDuckingCommand.h"
#import "VEDuckingEffect.h"
#import "VETimeline.h"
#import "VEClip.h"

@implementation VEDuckingCommand
{
  VETimeline *_timeline;
  NSString *_clipID;
  BOOL _duckEnabled;
  double _reduction;
  double _transitionDuration;
  VEDuckingEffect *_previousEffect;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                     duckEnabled:(BOOL)enabled
                        reduction:(double)reduction
              transitionDuration:(double)transitionDuration
{
  self = [super initWithName:_(@"Audio Ducking")];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clipID copy];
      _duckEnabled = enabled;
      _reduction = reduction;
      _transitionDuration = transitionDuration;
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_previousEffect release];
  [super dealloc];
}

- (VEClip *)targetClip
{
  return [_timeline clipWithID:_clipID];
}

- (BOOL)isValid
{
  return _timeline != nil && _clipID != nil && [self targetClip] != nil;
}

- (BOOL)execute
{
  VEClip *clip = [self targetClip];
  if (clip == nil)
    return NO;

  if (_previousEffect == nil)
    _previousEffect = [[clip duckingEffect] copy];

  if (_duckEnabled)
    {
      if (clip.duckingEffect == nil)
        clip.duckingEffect = [VEDuckingEffect duckingEffect];
      clip.duckingEffect.enabled = YES;
      clip.duckingEffect.reduction = _reduction;
      clip.duckingEffect.transitionDuration = _transitionDuration;
    }
  else
    {
      clip.duckingEffect.enabled = NO;
    }
  return YES;
}

- (void)undo
{
  VEClip *clip = [self targetClip];
  if (clip == nil)
    return;

  if (_previousEffect != nil)
    clip.duckingEffect = _previousEffect;
  else
    clip.duckingEffect = nil;
}

- (void)redo
{
  VEClip *clip = [self targetClip];
  if (clip == nil)
    return;

  if (_duckEnabled)
    {
      if (clip.duckingEffect == nil)
        clip.duckingEffect = [VEDuckingEffect duckingEffect];
      clip.duckingEffect.enabled = YES;
      clip.duckingEffect.reduction = _reduction;
      clip.duckingEffect.transitionDuration = _transitionDuration;
    }
  else
    {
      clip.duckingEffect.enabled = NO;
    }
}

@end
