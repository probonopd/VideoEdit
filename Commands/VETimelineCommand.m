/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimelineCommand.h"
#import "VECaptionTies.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VETrack.h"
#import "VEClip.h"

/* Which clips are on which track, the state of every clip, and where the
 * markers and subtitles are. */
@interface VETimelineState : NSObject
{
@public
  NSMapTable *_clipsByTrack;
  NSMapTable *_stateByClip;
  NSMapTable *_timeByMarker;
  /* Nil when the edit leaves them alone. */
  NSArray<VESubtitle *> *_subtitles;
  VETimeline *_timeline;
}
- (instancetype)initWithTimeline:(VETimeline *)timeline;
- (void)forgetWhatEquals:(VETimelineState *)other;
- (void)restore;
@end

@implementation VETimelineState

- (instancetype)initWithTimeline:(VETimeline *)timeline
{
  self = [super init];
  if (self != nil)
    {
      _clipsByTrack = [[NSMapTable strongToStrongObjectsMapTable] retain];
      _stateByClip = [[NSMapTable strongToStrongObjectsMapTable] retain];
      for (VETrack *track in timeline.tracks)
        {
          NSArray<VEClip *> *clips = track.clips;
          [_clipsByTrack setObject:clips forKey:track];
          for (VEClip *clip in clips)
            [_stateByClip setObject:[clip serializedRepresentation]
                             forKey:clip];
        }
      _timeline = timeline;
      _timeByMarker = [[NSMapTable strongToStrongObjectsMapTable] retain];
      for (VETimelineMarker *marker in timeline.markers)
        [_timeByMarker setObject:@(marker.time) forKey:marker];
      _subtitles = [[timeline.owner subtitles] copy];
    }
  return self;
}

- (void)dealloc
{
  [_clipsByTrack release];
  [_stateByClip release];
  [_timeByMarker release];
  [_subtitles release];
  [super dealloc];
}

/* The same objects in the same order. */
static BOOL SameClips(NSArray *a, NSArray *b)
{
  if ([a count] != [b count])
    return NO;
  for (NSUInteger i = 0; i < [a count]; i++)
    if (a[i] != b[i])
      return NO;
  return YES;
}

/* An edit touches a few clips of possibly hundreds; the others need not be
 * kept for as long as it can be undone. Works on both states at once. */
- (void)forgetWhatEquals:(VETimelineState *)other
{
  for (VETrack *track in [[_clipsByTrack keyEnumerator] allObjects])
    if (SameClips([_clipsByTrack objectForKey:track],
                  [other->_clipsByTrack objectForKey:track]))
      {
        [_clipsByTrack removeObjectForKey:track];
        [other->_clipsByTrack removeObjectForKey:track];
      }
  for (VEClip *clip in [[_stateByClip keyEnumerator] allObjects])
    if ([[_stateByClip objectForKey:clip]
          isEqual:[other->_stateByClip objectForKey:clip]])
      {
        [_stateByClip removeObjectForKey:clip];
        [other->_stateByClip removeObjectForKey:clip];
      }
  for (VETimelineMarker *marker in [[_timeByMarker keyEnumerator] allObjects])
    if ([[_timeByMarker objectForKey:marker]
          isEqual:[other->_timeByMarker objectForKey:marker]])
      {
        [_timeByMarker removeObjectForKey:marker];
        [other->_timeByMarker removeObjectForKey:marker];
      }
  if (SameClips(_subtitles, other->_subtitles))
    {
      [_subtitles release];
      _subtitles = nil;
      [other->_subtitles release];
      other->_subtitles = nil;
    }
}

- (void)restore
{
  /* Positions first: a track sorts by them when clips are added. */
  for (VEClip *clip in [[_stateByClip keyEnumerator] allObjects])
    [clip restoreFromSerializedRepresentation:[_stateByClip objectForKey:clip]];
  for (VETrack *track in [[_clipsByTrack keyEnumerator] allObjects])
    {
      [track removeAllClips];
      for (VEClip *clip in [_clipsByTrack objectForKey:track])
        [track addClip:clip];
    }
  for (VETimelineMarker *marker in [[_timeByMarker keyEnumerator] allObjects])
    marker.time = [[_timeByMarker objectForKey:marker] doubleValue];
  if (_subtitles != nil)
    [_timeline.owner setSubtitles:_subtitles];
}

@end

@implementation VETimelineCommand
{
  VETimelineState *_before;
  VETimelineState *_after;
}

- (void)dealloc
{
  [_before release];
  [_after release];
  [super dealloc];
}

- (BOOL)perform
{
  [self doesNotRecognizeSelector:_cmd];
  return NO;
}

- (void)moveNotes:(VENoteTies *)ties
{
  [ties follow];
}

- (BOOL)execute
{
  if (![self isValid])
    return NO;

  VETimelineState *before =
    [[VETimelineState alloc] initWithTimeline:_timeline];
  VECaptionTies *captions =
    [[[VECaptionTies alloc] initWithTimeline:_timeline] autorelease];
  VENoteTies *notes =
    [[[VENoteTies alloc] initWithTimeline:_timeline] autorelease];
  if (![self perform])
    {
      [before restore];
      [before release];
      return NO;
    }
  [captions follow];
  [self moveNotes:notes];
  [_before release];
  _before = before;
  [_after release];
  _after = [[VETimelineState alloc] initWithTimeline:_timeline];
  [_before forgetWhatEquals:_after];
  return YES;
}

- (void)undo
{
  [_before restore];
}

- (void)redo
{
  [_after restore];
}

@end
