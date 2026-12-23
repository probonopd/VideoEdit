/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAddSoundCommand.h"

#import "VEClip.h"
#import "VETimeline.h"
#import "VETrack.h"

@implementation VEAddSoundCommand
{
  VETimeline *_timeline;
  NSArray<VEClip *> *_clips;
  NSString *_preferredTrackID;
  double _start;
  double _end;
  VETrack *_addedTrack;
  VETrackKind _trackKind;
}

@synthesize trackKind = _trackKind;

- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips
                preferredTrackID:(NSString *)trackID
                          atTime:(double)time
                            name:(NSString *)name
{
  self = [super initWithName: name];
  if (self != nil)
    {
      _timeline = timeline;
      _trackKind = VETrackKindMusic;
      _preferredTrackID = [trackID copy];
      _start = _end = time;
      NSMutableArray<VEClip *> *placed = [NSMutableArray array];
      for (VEClip *clip in clips)
        {
          VEClip *copy = [[clip copy] autorelease];
          copy.timelineStart = _end;
          _end += [copy timelineDuration];
          [placed addObject: copy];
        }
      _clips = [placed copy];
    }
  return self;
}

- (void)dealloc
{
  [_clips release];
  [_preferredTrackID release];
  [_addedTrack release];
  [super dealloc];
}

- (BOOL)isValid
{
  return _timeline != nil && [_clips count] > 0 && _start >= 0.0;
}

- (BOOL)isFree:(VETrack *)track
{
  for (VEClip *other in track.clips)
    if (other.timelineStart < _end && other.timelineEnd > _start)
      return NO;
  return YES;
}

- (VETrack *)freeTrack
{
  VETrack *preferred = _preferredTrackID != nil
    ? [_timeline trackWithID: _preferredTrackID] : nil;
  if (preferred != nil && [self isFree: preferred])
    return preferred;
  for (VETrack *track in _timeline.tracks)
    if (track.kind == _trackKind && [self isFree: track])
      return track;
  return nil;
}

/* Redo adds the track of the first run again, so commands recorded after
 * it still find that track by its identity. */
- (BOOL)execute
{
  if (![self isValid])
    return NO;
  VETrack *track = [self freeTrack];
  if (track == nil && _addedTrack == nil)
    _addedTrack = [[_timeline addTrackOfKind: _trackKind
      mediaType: _trackKind == VETrackKindMusic
                   ? VETrackMediaTypeAudio : VETrackMediaTypeVideo] retain];
  else if (track == nil)
    [_timeline addTrack: _addedTrack];
  for (VEClip *clip in _clips)
    [track ?: _addedTrack addClip: [[clip copy] autorelease]];
  return YES;
}

- (void)undo
{
  for (VEClip *clip in _clips)
    [_timeline dropClipWithID: clip.uniqueID];
  if (_addedTrack != nil)
    [_timeline removeTrack: _addedTrack];
}

@end
