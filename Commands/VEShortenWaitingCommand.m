/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEShortenWaitingCommand.h"
#import "VEClip.h"
#import "VEEditingCommands.h"
#import "VEKeyframes.h"
#import "VETimeline.h"
#import "VETrack.h"

@implementation VEShortenWaitingCommand
{
  NSString *_clipID;
  NSArray<NSString *> *_soundIDs;
  NSArray<NSArray<NSNumber *> *> *_ranges;
  double _speed;
  double _soundFade;
}

@synthesize soundFade = _soundFade;

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                        soundIDs:(NSArray<NSString *> *)soundIDs
                          ranges:(NSArray<NSArray<NSNumber *> *> *)ranges
                           speed:(double)speed
{
  self = [super initWithName: speed > 0.0 ? _(@"Speed Up Waiting")
                                          : _(@"Cut Waiting")];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clipID copy];
      _soundIDs = [soundIDs copy];
      _ranges = [ranges copy];
      _speed = speed;
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_soundIDs release];
  [_ranges release];
  [super dealloc];
}

- (BOOL)isValid
{
  return [_ranges count] > 0
    && [_timeline trackContainingClipID: _clipID] == _timeline.mainTrack;
}

/* Where something is afterwards that was at a time before. */
- (double)newTime:(double)time ranges:(NSArray<NSArray<NSNumber *> *> *)ranges
{
  double gone = 0.0;
  for (NSArray<NSNumber *> *range in ranges)
    {
      double begin = [range[0] doubleValue], end = [range[1] doubleValue];
      double part = MAX(0.0, MIN(time, end) - begin);
      gone += _speed > 0.0 ? part * (1.0 - 1.0 / _speed) : part;
    }
  return time - gone;
}

/* The clip between two times, with the rest of it on both sides. */
- (NSString *)cutOutOfClip:(NSString *)clipID
                      from:(double)begin to:(double)end
{
  VEClip *clip = [_timeline clipWithID: clipID];
  if (clip.timelineStart >= end || clip.timelineEnd <= begin)
    return nil;
  [_timeline splitClipWithID: clipID atTime: end];
  if (clip.timelineStart >= begin - 1e-6)
    return clipID;
  return [_timeline splitClipWithID: clipID atTime: begin];
}

/* The sounds beside the picture are cut a little more generously: what is
 * left of one before the range is too short to stay for itself, and would
 * lie under the wrong picture. */
- (NSString *)cutOutOfSound:(NSString *)soundID
                       from:(double)begin to:(double)end
{
  NSString *cut = [self cutOutOfClip: soundID from: begin to: end];
  VEClip *sound = [_timeline clipWithID: soundID];
  if (cut == nil && sound != nil && sound.timelineStart < end - 1e-6
      && sound.timelineEnd > begin + 1e-6)
    return soundID;
  return cut;
}

/* Softens both sides of what is cut out. */
- (void)fadeAround:(NSString *)clipID
{
  VEClip *cut = [_timeline clipWithID: clipID];
  VETrack *track = [_timeline trackContainingClipID: clipID];
  for (VEClip *clip in track.clips)
    {
      if (clip == cut || ![clip.assetID isEqualToString: cut.assetID])
        continue;
      double most = clip.timelineDuration / 2.0;
      if (fabs(clip.timelineEnd - cut.timelineStart) < 1e-6)
        clip.fadeOutSeconds =
          MAX(clip.fadeOutSeconds, MIN(_soundFade, most));
      if (fabs(clip.timelineStart - cut.timelineEnd) < 1e-6)
        clip.fadeInSeconds = MAX(clip.fadeInSeconds, MIN(_soundFade, most));
    }
}

- (void)speedUp:(VEClip *)clip
{
  clip.speed *= _speed;
  clip.muted = YES;
  for (VEKeyframes *track in [clip allKeyframeTracks])
    {
      NSArray<NSNumber *> *times = [track keyTimes];
      for (NSNumber *time in times)
        {
          double value = [track valueAtTime: [time doubleValue]];
          VEKeyframeStyle style = [track styleAtTime: [time doubleValue]];
          [track removeValueAtTime: [time doubleValue]];
          [track setValue: value atTime: [time doubleValue] / _speed];
          [track setStyle: style atTime: [time doubleValue] / _speed];
        }
    }
}

- (BOOL)perform
{
  NSMutableArray<NSString *> *pictures = [NSMutableArray array];
  NSMutableArray<NSArray<NSNumber *> *> *cut = [NSMutableArray array];
  NSMutableArray<NSString *> *silenced = [NSMutableArray array];
  /* From the end, so that the first part keeps the clip's identity. */
  for (NSArray<NSNumber *> *range in [_ranges reverseObjectEnumerator])
    {
      double begin = [range[0] doubleValue], end = [range[1] doubleValue];
      NSString *picture = [self cutOutOfClip: _clipID from: begin to: end];
      if (picture == nil)
        continue;
      [pictures addObject: picture];
      [cut insertObject: range atIndex: 0];
      for (NSString *soundID in _soundIDs)
        {
          NSString *sound = [self cutOutOfSound: soundID from: begin to: end];
          if (sound != nil)
            [silenced addObject: sound];
        }
    }
  if ([pictures count] == 0)
    return NO;

  if (_soundFade > 0.0)
    for (NSString *clipID in
           [pictures arrayByAddingObjectsFromArray: silenced])
      [self fadeAround: clipID];
  for (NSString *sound in silenced)
    [_timeline dropClipWithID: sound];
  VEClipRoom *room =
    [[[VEClipRoom alloc] initWithTimeline: _timeline] autorelease];
  for (VETrack *track in _timeline.tracks)
    if (track != _timeline.mainTrack)
      for (VEClip *clip in track.clips)
        clip.timelineStart = [self newTime: clip.timelineStart ranges: cut];
  if (_speed > 0.0)
    {
      for (NSString *picture in pictures)
        [self speedUp: [_timeline clipWithID: picture]];
      [_timeline packMainTrack];
    }
  else
    [_timeline removeClipsClosingGap: pictures];
  [room makeRoomExceptForClips: nil];
  return YES;
}

@end
