/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECaptionTies.h"

#import "VEClip.h"
#import "VEClip+Keystrokes.h"
#import "VETimeline.h"
#import "VETrack.h"

#include <math.h>

/* Shorter than this a caption is only a flicker. */
static const double kShortest = 0.1;
static const double kSame = 1e-4;

/* What one caption was over. */
@interface VECaptionTie : NSObject
{
@public
  NSString *_captionID;
  NSString *_pictureID;
  NSString *_assetID;
  double _start;
  double _sourceTime;
}
@end

@implementation VECaptionTie
- (void)dealloc
{
  [_captionID release];
  [_pictureID release];
  [_assetID release];
  [super dealloc];
}
@end

@implementation VECaptionTies
{
  VETimeline *_timeline;
  NSMutableArray<VECaptionTie *> *_ties;
  /* Clip, track and state of every caption before the edit. */
  NSMutableArray<NSArray *> *_before;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
{
  self = [super init];
  if (self != nil)
    {
      _timeline = timeline;
      _ties = [NSMutableArray new];
      _before = [NSMutableArray new];
      for (VETrack *track in timeline.tracks)
        if (track.kind == VETrackKindTitles)
          for (VEClip *clip in track.clips)
            if ([clip isKeystrokeCaption])
              {
                [_before addObject:
                  @[ clip, track, [clip serializedRepresentation] ]];
                [self tieCaption: clip];
              }
    }
  return self;
}

- (void)dealloc
{
  [_ties release];
  [_before release];
  [super dealloc];
}

- (void)tieCaption:(VEClip *)caption
{
  double start = caption.timelineStart;
  VEClip *under = nil;
  for (VEClip *picture in _timeline.mainTrack.clips)
    if (picture.timelineStart <= start + kSame
        && picture.timelineEnd > start + kSame)
      under = picture;
  if (under == nil || under.assetID == nil || under.isFrozen)
    return;
  VECaptionTie *tie = [[VECaptionTie new] autorelease];
  tie->_captionID = [caption.uniqueID copy];
  tie->_pictureID = [under.uniqueID copy];
  tie->_assetID = [under.assetID copy];
  tie->_start = start;
  tie->_sourceTime = [under sourceTimeAtTimelineTime: start];
  [_ties addObject: tie];
}

/* Where the moment is now; NAN when it is not in the film. The picture may
 * have been cut in two, so another clip of the same media can have it. */
- (double)placeOfTie:(VECaptionTie *)tie
{
  VEClip *picture = [_timeline clipWithID: tie->_pictureID];
  if (picture != nil && ![picture.assetID isEqualToString: tie->_assetID])
    return tie->_start;
  if (picture.isFrozen)
    return tie->_start;
  double place = picture == nil ? NAN
    : [picture timelineTimeAtSourceTime: tie->_sourceTime];
  if (!isnan(place) && place < picture.timelineEnd - kSame)
    return place;
  place = NAN;
  for (VEClip *other in _timeline.mainTrack.clips)
    {
      if (![other.assetID isEqualToString: tie->_assetID])
        continue;
      double there = [other timelineTimeAtSourceTime: tie->_sourceTime];
      if (!isnan(there) && there < other.timelineEnd - kSame
          && (isnan(place)
              || fabs(there - tie->_start) < fabs(place - tie->_start)))
        place = there;
    }
  return place;
}

- (void)follow
{
  NSMutableSet<VETrack *> *touched = [NSMutableSet set];
  for (VECaptionTie *tie in _ties)
    {
      VEClip *caption = [_timeline clipWithID: tie->_captionID];
      VETrack *track = [_timeline trackContainingClipID: tie->_captionID];
      double place = [self placeOfTie: tie];
      if (caption == nil || fabs(place - tie->_start) < kSame)
        continue;
      [touched addObject: track];
      if (isnan(place))
        [track removeClip: caption];
      else
        caption.timelineStart = place;
    }
  for (VETrack *track in touched)
    {
      [self sortClipsOn: track];
      [self separateCaptionsOn: track];
    }
}

/* A track sorts by position when a clip is added, not when one moves. */
- (void)sortClipsOn:(VETrack *)track
{
  NSArray<VEClip *> *clips = [[track.clips copy] autorelease];
  [track removeAllClips];
  for (VEClip *clip in clips)
    [track addClip: clip];
}

/* A faster picture brings captions closer together; each gives way to the
 * next. */
- (void)separateCaptionsOn:(VETrack *)track
{
  NSArray<VEClip *> *clips = [[track.clips copy] autorelease];
  for (NSUInteger i = 0; i + 1 < [clips count]; i++)
    {
      VEClip *clip = clips[i];
      double end = clips[i + 1].timelineStart;
      if (![clip isKeystrokeCaption] || clip.timelineEnd <= end + kSame)
        continue;
      if (end - clip.timelineStart < kShortest)
        [track removeClip: clip];
      else
        [clip setTimelineEndTime: end];
    }
}

- (void)restore
{
  for (NSArray *noted in _before)
    {
      VEClip *clip = noted[0];
      VEClip *there = [_timeline clipWithID: clip.uniqueID];
      [(there ?: clip) restoreFromSerializedRepresentation: noted[2]];
      if (there == nil)
        [(VETrack *)noted[1] addClip: clip];
    }
  for (VETrack *track in _timeline.tracks)
    if (track.kind == VETrackKindTitles)
      [self sortClipsOn: track];
}

@end
