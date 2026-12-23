/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMulticamCommands.h"
#import "VEEditingCommands.h"
#import "VETrack.h"
#import "VEClip.h"

static const double kEpsilon = 1e-6;

@implementation VECutToAngleCommand
{
  NSInteger _angle;
  double _time;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                           angle:(NSInteger)angle
                          atTime:(double)time
{
  self = [super initWithName: _(@"Cut to Angle")];
  if (self != nil)
    {
      _timeline = timeline;
      _angle = angle;
      _time = time;
    }
  return self;
}

/* The tracks that hold angles 2, 3, ...: the video tracks named V2, V3
 * and so on, the names the user sees on their headers. */
- (NSArray<VETrack *> *)angleTracks
{
  NSMutableArray<VETrack *> *tracks = [NSMutableArray array];
  for (NSInteger angle = 2; ; angle++)
    {
      NSString *name = [NSString stringWithFormat: @"V%ld", (long)angle];
      VETrack *found = nil;
      for (VETrack *track in _timeline.tracks)
        if (track.kind == VETrackKindOverlay
            && [[_timeline nameForTrack: track] isEqualToString: name])
          found = track;
      if (found == nil)
        break;
      [tracks addObject: found];
    }
  return tracks;
}

- (BOOL)hasCamera
{
  NSArray<VETrack *> *tracks = [[NSArray arrayWithObject: _timeline.mainTrack]
    arrayByAddingObjectsFromArray: [self angleTracks]];
  if (_angle < 1 || _angle > (NSInteger)[tracks count])
    return NO;
  for (VEClip *clip in tracks[_angle - 1].clips)
    if (clip.timelineEnd > _time + kEpsilon)
      return YES;
  return NO;
}

- (double)opacityOfAngleTrackAtIndex:(NSUInteger)index
{
  return (NSInteger)index + 2 == _angle ? 1.0 : 0.0;
}

- (BOOL)isValid
{
  if (_timeline == nil || _time < 0.0 || ![self hasCamera])
    return NO;
  NSArray<VETrack *> *tracks = [self angleTracks];
  double until = [self nextCutInTracks: tracks];
  for (NSUInteger index = 0; index < [tracks count]; index++)
    for (VEClip *clip in tracks[index].clips)
      if (clip.timelineEnd > _time + kEpsilon
          && clip.timelineStart < until - kEpsilon
          && fabs(clip.opacity - [self opacityOfAngleTrackAtIndex: index])
               >= kEpsilon)
        return YES;
  return NO;
}

/* Where the next cut lies: a place after the time where two parts of
 * one clip meet, left there by an earlier cut. */
- (double)nextCutInTracks:(NSArray<VETrack *> *)tracks
{
  double next = INFINITY;
  for (VETrack *track in tracks)
    {
      NSArray<VEClip *> *clips = track.clips;
      for (NSUInteger i = 0; i + 1 < [clips count]; i++)
        {
          VEClip *left = clips[i];
          VEClip *right = clips[i + 1];
          BOOL oneClip = [left.assetID isEqualToString: right.assetID]
            && fabs(left.timelineEnd - right.timelineStart) < kEpsilon
            && fabs(left.sourceOut - right.sourceIn) < kEpsilon;
          if (oneClip && right.timelineStart > _time + kEpsilon)
            next = MIN(next, right.timelineStart);
        }
    }
  return next;
}

- (BOOL)perform
{
  NSArray<VETrack *> *tracks = [self angleTracks];
  for (VETrack *track in tracks)
    for (VEClip *clip in [[track.clips copy] autorelease])
      if (clip.timelineStart < _time - kEpsilon
          && clip.timelineEnd > _time + kEpsilon)
        {
          VESplitClipCommand *split =
            [[[VESplitClipCommand alloc] initWithTimeline: _timeline
                                                   clipID: clip.uniqueID
                                                   atTime: _time]
              autorelease];
          if (![split execute])
            return NO;
        }

  double until = [self nextCutInTracks: tracks];
  for (NSUInteger index = 0; index < [tracks count]; index++)
    {
      double opacity = [self opacityOfAngleTrackAtIndex: index];
      for (VEClip *clip in [[tracks[index].clips copy] autorelease])
        {
          if (clip.timelineStart < _time - kEpsilon
              || clip.timelineStart >= until - kEpsilon
              || fabs(clip.opacity - opacity) < kEpsilon)
            continue;
          clip.opacity = opacity;
        }
    }
  return YES;
}

@end
