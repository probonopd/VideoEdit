/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeedCommand.h"
#import "VEClip+Edits.h"
#import "VEClip.h"
#import "VEEditingCommands.h"
#import "VEProject+Clips.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"

/* Two devices do not begin at the same moment, and no clip is cut into
 * shorter pieces. */
static const double kNear = 0.1 + 1e-6;

@implementation VESpeedCommand
{
  VEProject *_project;
  NSArray<NSString *> *_clipIDs;
  double _speed;
  NSNumber *_keepsPitch;
  NSString *_coalescingKey;
}

@synthesize coalescingKey = _coalescingKey;

+ (NSArray<VEClip *> *)soundsPlayingAlongWith:(NSArray<VEClip *> *)clips
                                    inProject:(VEProject *)project
{
  NSMutableArray<VEClip *> *sounds = [NSMutableArray array];
  for (VEClip *clip in clips)
    for (VEClip *sound in [project soundsRecordedWithClip: clip])
      if ([clips indexOfObjectIdenticalTo: sound] == NSNotFound
          && [sounds indexOfObjectIdenticalTo: sound] == NSNotFound)
        [sounds addObject: sound];
  return sounds;
}

- (instancetype)initWithProject:(VEProject *)project
                          clips:(NSArray<VEClip *> *)clips
                          speed:(double)speed
                     keepsPitch:(NSNumber *)keepsPitch
{
  if (!(speed >= VESlowestSpeed && speed <= VEFastestSpeed))
    [NSException raise: NSInvalidArgumentException
                format: @"A clip cannot play at %g times its speed", speed];
  self = [super initWithName: _(@"Change Speed")];
  if (self != nil)
    {
      _project = project;
      _timeline = project.timeline;
      _clipIDs = [[clips valueForKey: @"uniqueID"] copy];
      _speed = speed;
      _keepsPitch = [keepsPitch retain];
    }
  return self;
}

- (void)dealloc
{
  [_clipIDs release];
  [_keepsPitch release];
  [_coalescingKey release];
  [super dealloc];
}

/* What stands still has no speed. */
- (NSArray<VEClip *> *)clips
{
  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (NSString *clipID in _clipIDs)
    {
      VEClip *clip = [_timeline clipWithID: clipID];
      if (clip != nil && ![_project isStill: clip])
        [clips addObject: clip];
    }
  return clips;
}

- (BOOL)isValid
{
  return [[self clips] count] > 0;
}

- (void)cutSound:(NSString *)soundID atTime:(double)time
{
  VEClip *sound = [_timeline clipWithID: soundID];
  if (time > sound.timelineStart + kNear && time < sound.timelineEnd - kNear)
    [_timeline splitClipWithID: soundID atTime: time];
}

/* The sounds of a clip, none of them longer than it. */
- (NSArray<VEClip *> *)soundsCutForClip:(VEClip *)clip
{
  for (VEClip *sound in [_project soundsRecordedWithClip: clip])
    {
      [self cutSound: sound.uniqueID atTime: clip.timelineEnd];
      [self cutSound: sound.uniqueID atTime: clip.timelineStart];
    }
  NSMutableArray<VEClip *> *sounds = [NSMutableArray array];
  for (VEClip *sound in [_project soundsRecordedWithClip: clip])
    if (sound.timelineStart > clip.timelineStart - kNear
        && sound.timelineEnd < clip.timelineEnd + kNear)
      [sounds addObject: sound];
  return sounds;
}

- (BOOL)perform
{
  NSArray<VEClip *> *clips = [self clips];
  NSMutableArray<VEClip *> *together = [NSMutableArray array];
  for (VEClip *clip in clips)
    if ([_timeline trackContainingClipID: clip.uniqueID]
          == _timeline.mainTrack)
      {
        [together addObject: clip];
        for (VEClip *sound in [self soundsCutForClip: clip])
          if ([together indexOfObjectIdenticalTo: sound] == NSNotFound)
            [together addObject: sound];
      }
  if ([together count] > 0)
    {
      VEPictureTies *ties =
        [[[VEPictureTies alloc] initWithTimeline: _timeline] autorelease];
      for (VEClip *clip in together)
        [clip playAtSpeed: _speed keepsPitch: _keepsPitch];
      [_timeline packMainTrack];
      [ties followStorylineWithMovedClips: nil];
    }
  for (VEClip *clip in clips)
    if ([together indexOfObjectIdenticalTo: clip] == NSNotFound)
      {
        VELengthChange *change =
          [[[VELengthChange alloc] initWithTimeline: _timeline clip: clip]
            autorelease];
        [clip playAtSpeed: _speed keepsPitch: _keepsPitch];
        [change moveFollowingClips];
      }
  return YES;
}

- (BOOL)canCoalesceWithCommand:(VECommand *)command
{
  if (_coalescingKey == nil || ![command isKindOfClass: [VESpeedCommand class]])
    return NO;
  VESpeedCommand *other = (VESpeedCommand *)command;
  return [other->_coalescingKey isEqualToString: _coalescingKey]
    && [other->_clipIDs isEqualToArray: _clipIDs];
}

- (BOOL)coalesceWithCommand:(VECommand *)command
{
  if (![self canCoalesceWithCommand: command])
    return NO;
  VESpeedCommand *other = (VESpeedCommand *)command;
  /* From the beginning: only the last speed counts for what lies over the
   * picture, too. */
  [other undo];
  [self undo];
  _speed = other->_speed;
  [_keepsPitch release];
  _keepsPitch = [other->_keepsPitch retain];
  return [self execute];
}

@end
