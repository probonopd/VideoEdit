/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAddRecordingCommand.h"

#import "VEAddSoundCommand.h"
#import "VEClip+Keystrokes.h"
#import "VEEditingCommands.h"
#import "VETimeline.h"
#import "VETrack.h"

/* A clip is not cut nearer to one of its ends than this. */
static const double kSmallestPiece = 0.11;

/* The record of a timeline command covers clips on tracks; this one also
 * takes away and brings back the tracks that were added. */
@interface VEAddCaptionsCommand ()
{
@protected
  NSArray<VEClip *> *_captions;
  NSArray<VETrack *> *_addedTracks;
}
- (void)placeCaptionsFrom:(double)start;
@end

@implementation VEAddCaptionsCommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                        captions:(NSArray<VEClip *> *)captions
{
  self = [super initWithName: _(@"Keystroke Captions")];
  if (self != nil)
    {
      _timeline = timeline;
      _captions = [captions copy];
    }
  return self;
}

- (void)dealloc
{
  [_captions release];
  [_addedTracks release];
  [super dealloc];
}

- (BOOL)isValid
{
  return _timeline != nil && [_captions count] > 0;
}

/* The first track of titles is where the user's own titles go; captions
 * that come one after the other all the time would be in their way. */
- (VETrack *)trackForCaptionsFrom:(double)start
{
  BOOL first = YES;
  for (VETrack *track in _timeline.tracks)
    {
      if (track.kind != VETrackKindTitles)
        continue;
      BOOL usable = !first;
      first = NO;
      for (VEClip *other in track.clips)
        {
          if (![other isKeystrokeCaption])
            usable = NO;
          for (VEClip *caption in _captions)
            if (other.timelineStart < start + caption.timelineEnd
                && other.timelineEnd > start + caption.timelineStart)
              usable = NO;
        }
      if (usable)
        return track;
    }
  return [_timeline addTrackOfKind: VETrackKindTitles
                         mediaType: VETrackMediaTypeVideo];
}

- (void)placeCaptionsFrom:(double)start
{
  if ([_captions count] == 0)
    return;
  VETrack *track = [self trackForCaptionsFrom: start];
  for (VEClip *caption in _captions)
    {
      VEClip *copy = [[caption copy] autorelease];
      copy.timelineStart = start + caption.timelineStart;
      [track addClip: copy];
    }
}

- (BOOL)perform
{
  [self placeCaptionsFrom: 0.0];
  return YES;
}

- (BOOL)execute
{
  NSArray<VETrack *> *before = [[_timeline.tracks copy] autorelease];
  if (![super execute])
    return NO;
  NSMutableArray<VETrack *> *added =
    [NSMutableArray arrayWithArray: _timeline.tracks];
  [added removeObjectsInArray: before];
  [_addedTracks release];
  _addedTracks = [added copy];
  return YES;
}

- (void)undo
{
  [super undo];
  for (VETrack *track in _addedTracks)
    [_timeline removeTrack: track];
}

- (void)redo
{
  for (VETrack *track in _addedTracks)
    [_timeline addTrack: track];
  [super redo];
}

@end

@implementation VEAddRecordingCommand
{
  VEClip *_picture;
  NSArray<VEClip *> *_sounds;
  double _time;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                         picture:(VEClip *)picture
                          sounds:(NSArray<VEClip *> *)sounds
                        captions:(NSArray<VEClip *> *)captions
                          atTime:(double)time
{
  self = [super initWithTimeline: timeline captions: captions];
  if (self != nil)
    {
      _picture = [picture copy];
      _sounds = [sounds copy];
      _time = MAX(0.0, time);
    }
  return self;
}

- (void)dealloc
{
  [_picture release];
  [_sounds release];
  [super dealloc];
}

- (NSString *)name
{
  return _(@"Add Recording");
}

- (BOOL)isValid
{
  return _timeline != nil && (_picture != nil || [_sounds count] > 0);
}

/* Inside the film the storyline is opened exactly at the time. */
- (VECommand *)commandForPicture
{
  double end = [_timeline.mainTrack lastClipEnd];
  if (_time >= end)
    return [[[VEAddClipsCommand alloc] initWithTimeline: _timeline
                                                  clips: @[ _picture ]]
             autorelease];
  double time = _time;
  VEClip *open = nil;
  int found = 0;
  for (VEClip *clip in _timeline.mainTrack.clips)
    if (_time > clip.timelineStart && _time < clip.timelineEnd)
      {
        open = clip;
        found++;
      }
  /* In a transition there are two, and the cut between them serves. */
  if (found == 1)
    {
      double before = _time - open.timelineStart;
      double behind = open.timelineEnd - _time;
      if (MIN(before, behind) <= kSmallestPiece)
        time = before < behind ? open.timelineStart : open.timelineEnd;
      else
        [_timeline splitClipWithID: open.uniqueID atTime: _time];
    }
  return [[[VEAddClipsCommand alloc] initWithTimeline: _timeline
                                                clips: @[ _picture ]
                                         insertAtTime: time] autorelease];
}

- (BOOL)perform
{
  double start = _time;
  if (_picture != nil)
    {
      if (![[self commandForPicture] execute])
        return NO;
      start = [[_timeline clipWithID: _picture.uniqueID] timelineStart];
    }
  for (VEClip *sound in _sounds)
    {
      VEAddSoundCommand *add =
        [[[VEAddSoundCommand alloc] initWithTimeline: _timeline
                                               clips: @[ sound ]
                                    preferredTrackID: nil
                                              atTime: start
                                                name: @""] autorelease];
      if (![add execute])
        return NO;
    }
  [self placeCaptionsFrom: start];
  return YES;
}

@end
