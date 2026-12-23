/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEHideAreaCommand.h"

#import "VEClip.h"
#import "VEEffect.h"
#import "VETimeline.h"

@implementation VEHideAreaCommand
{
  NSArray<NSString *> *_clipIDs;
  VEEffect *_effect;
  double _time;
  NSMutableArray<NSString *> *_hidden;
}

@synthesize hiddenClipIDs = _hidden;

- (instancetype)initWithTimeline:(VETimeline *)timeline
                         clipIDs:(NSArray<NSString *> *)clipIDs
                          effect:(VEEffect *)effect
                          atTime:(double)time
{
  self = [super initWithName: _(@"Hide Area")];
  if (self != nil)
    {
      _timeline = timeline;
      _clipIDs = [clipIDs copy];
      _effect = [effect copy];
      _time = time;
      _hidden = [NSMutableArray new];
    }
  return self;
}

- (void)dealloc
{
  [_clipIDs release];
  [_effect release];
  [_hidden release];
  [super dealloc];
}

- (BOOL)isValid
{
  return _timeline != nil && [_clipIDs count] > 0;
}

- (BOOL)perform
{
  for (NSString *clipID in _clipIDs)
    {
      VEClip *clip = [_timeline clipWithID: clipID];
      if (clip == nil || clip.timelineEnd <= _time + 1e-6)
        continue;
      /* None when the time is at the beginning of the clip, or so near to an
       * end that no piece would be left: then it is hidden in all of it. */
      NSString *behind = clip.timelineStart < _time
        ? [_timeline splitClipWithID: clipID atTime: _time] : nil;
      if (behind != nil)
        clip = [_timeline clipWithID: behind];
      VEEffect *effect = [_effect copy];
      [clip.effects addObject: effect];
      [effect release];
      [_hidden addObject: clip.uniqueID];
    }
  return [_hidden count] > 0;
}

@end
