/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VERemoveRangeCommand.h"
#import "VEClip.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VESubtitle.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VETrack.h"

static const double kSame = 1e-6;
/* -[VETimeline splitClipWithID:atTime:] makes no shorter pieces. */
static const double kShortestHalf = 0.1;
/* Nobody could read a subtitle that is shorter. */
static const double kShortestSubtitle = 0.1;

/* What becomes of one clip. */
@interface VERangeCut : NSObject
{
@public
  VEClip *_clip;
  /* Of the clip's own length, how much stays before the range, and where
   * what stays after it begins; that is the length when nothing does. */
  double _before;
  double _after;
  double _length;
  double _oldStart;
}
@end

@implementation VERangeCut
- (void)dealloc
{
  [_clip release];
  [super dealloc];
}
@end

@implementation VERemoveRangeCommand
{
  VEProject *_project;
  double _from;
  double _to;
  BOOL _closesGap;
  /* How far what comes after the range has moved. */
  double _movedBy;
}

- (instancetype)initWithProject:(VEProject *)project
                           from:(double)from
                             to:(double)to
                      closesGap:(BOOL)closesGap
{
  self = [super initWithName: closesGap ? _(@"Ripple Delete Range")
                                        : _(@"Lift Range")];
  if (self != nil)
    {
      _project = project;
      _timeline = project.timeline;
      _from = from;
      _to = to;
      _closesGap = closesGap;
    }
  return self;
}

- (double)shortestPiece
{
  return 0.5 / _project.settings.fps;
}

- (BOOL)isValid
{
  if (_timeline == nil || _from < 0.0 || _to - _from < [self shortestPiece])
    return NO;
  for (VEClip *clip in [_timeline allClips])
    if (clip.timelineStart < _to - kSame && clip.timelineEnd > _from + kSame)
      return YES;
  for (VESubtitle *subtitle in _project.subtitles)
    if (subtitle.startTime < _to - kSame && subtitle.endTime > _from + kSame)
      return YES;
  return NO;
}

#pragma mark - Clips

- (NSArray<VERangeCut *> *)cutsOnTrack:(VETrack *)track
{
  NSArray<VEClip *> *clips = [track.clips sortedArrayUsingComparator:
    ^NSComparisonResult(VEClip *a, VEClip *b) {
      return [@(a.timelineStart) compare: @(b.timelineStart)];
    }];
  double least = [self shortestPiece];
  NSMutableArray<VERangeCut *> *cuts = [NSMutableArray array];
  for (VEClip *clip in clips)
    {
      VERangeCut *cut = [[VERangeCut new] autorelease];
      cut->_clip = [clip retain];
      cut->_length = [clip timelineDuration];
      cut->_oldStart = clip.timelineStart;
      cut->_before = MIN(MAX(_from - clip.timelineStart, 0.0), cut->_length);
      cut->_after = MIN(MAX(_to - clip.timelineStart, 0.0), cut->_length);
      if (cut->_before < least)
        cut->_before = 0.0;
      if (cut->_length - cut->_after < least)
        cut->_after = cut->_length;
      [cuts addObject: cut];
    }
  return cuts;
}

/* In a transition two clips of the storyline play at once. Before the
 * range the first of them stays, after it the second, each alone, so that
 * the film gets shorter by just the range. */
- (void)separateOverlappingCuts:(NSArray<VERangeCut *> *)cuts
{
  for (NSUInteger i = 1; i < [cuts count]; i++)
    {
      VERangeCut *first = cuts[i - 1], *second = cuts[i];
      double end = first->_oldStart + first->_length;
      if (second->_oldStart > end - kSame)
        continue;
      if (_from > second->_oldStart + kSame && _from < end + kSame)
        {
          second->_before = 0.0;
          [first->_clip setTransitionOut: nil];
        }
      if (_to > second->_oldStart - kSame && _to < end - kSame)
        first->_after = first->_length;
    }
}

/* The clip that stays before the range or after it is a part of the one it
 * was: it moves, and begins and ends, as that one does. */
- (void)keepMotionOf:(VEClip *)clip
{
  if (clip.autoMotionPreset != VEAutoMotionPresetNone
      || [clip.titlePayload[VETitleAnimationDurationKey] doubleValue] > 0.0)
    [clip fixMotion];
}

- (void)removeFrom:(VEClip *)clip titleFade:(NSString *)key
{
  if (clip.titlePayload[key] == nil)
    return;
  NSMutableDictionary *payload =
    [[clip.titlePayload mutableCopy] autorelease];
  [payload removeObjectForKey: key];
  clip.titlePayload = payload;
}

/* The part after the range, or nil. */
- (VEClip *)carryOut:(VERangeCut *)cut
{
  VEClip *clip = cut->_clip;
  double rest = cut->_length - cut->_after;
  if (cut->_before >= cut->_length)
    return nil;
  if (cut->_after <= 0.0)
    return clip;
  if (cut->_before > 0.0 && rest > 0.0)
    {
      /* Too short for a cut on both sides: the longer part stays. */
      if (cut->_after <= kShortestHalf || rest <= kShortestHalf)
        {
          if (cut->_before < rest)
            cut->_before = 0.0;
          else
            rest = 0.0;
        }
    }
  if (cut->_before <= 0.0 && rest <= 0.0)
    {
      [_timeline dropClipWithID: clip.uniqueID];
      return nil;
    }

  VEClip *right = nil;
  if (cut->_before > 0.0 && rest > 0.0)
    {
      NSString *rightID =
        [_timeline splitClipWithID: clip.uniqueID
                            atTime: clip.timelineStart + cut->_after];
      right = [_timeline clipWithID: rightID];
    }
  [self keepMotionOf: clip];
  if (cut->_before > 0.0)
    {
      [clip setTimelineEndTime: clip.timelineStart + cut->_before];
      clip.transitionOut = nil;
      clip.fadeOutSeconds = 0.0;
      clip.opacityFadeOutDuration = 0.0;
      [self removeFrom: clip titleFade: VETitleFadeOutSecondsKey];
      return right;
    }
  [clip setTimelineStartTime: clip.timelineStart + cut->_after];
  clip.transitionIn = nil;
  clip.fadeInSeconds = 0.0;
  clip.opacityFadeInDuration = 0.0;
  [self removeFrom: clip titleFade: VETitleFadeInSecondsKey];
  return clip;
}

/* Answers how far what comes after the range has moved. */
- (double)cutStoryline
{
  NSArray<VERangeCut *> *cuts = [self cutsOnTrack: _timeline.mainTrack];
  [self separateOverlappingCuts: cuts];
  VEClip *next = nil, *last = nil;
  double start = _to;
  for (VERangeCut *cut in cuts)
    {
      VEClip *after = [self carryOut: cut];
      if (cut->_before > 0.0)
        last = cut->_clip;
      if (after != nil && next == nil)
        {
          next = after;
          start = MAX(_to, cut->_oldStart);
        }
    }
  [_timeline packMainTrack];
  if (next == nil)
    return _closesGap ? _from - _to : 0.0;
  if (_closesGap)
    return next.timelineStart - start;

  double gap = start - (last != nil ? last.timelineEnd : 0.0);
  if (gap < [self shortestPiece])
    return 0.0;
  VEClip *black = [[VEClip gapWithDuration: gap] autorelease];
  if (last != nil)
    [_timeline insertClipsIntoMain: @[ black ] afterClip: last];
  else
    [_timeline insertClipsIntoMain: @[ black ] atIndex: 0];
  return 0.0;
}

- (void)cutTrack:(VETrack *)track movingBy:(double)by
{
  for (VERangeCut *cut in [self cutsOnTrack: track])
    [self carryOut: cut].timelineStart += by;
}

#pragma mark - Subtitles and markers

/* What is left of the subtitles, with those behind the range moved. One that
 * goes on on both sides stays one when they come together. */
- (void)cutSubtitles
{
  double from = _from, to = _to, by = _movedBy;
  NSMutableArray<VESubtitle *> *kept = [NSMutableArray array];
  BOOL joins = by < -kSame;
  void (^keep)(VESubtitle *, double, double) =
    ^(VESubtitle *subtitle, double start, double end) {
      if (end - start < kShortestSubtitle)
        return;
      VESubtitle *part = [[subtitle copy] autorelease];
      part.startTime = start;
      part.endTime = end;
      [kept addObject: part];
    };
  for (VESubtitle *subtitle in _project.subtitles)
    {
      double start = subtitle.startTime, end = subtitle.endTime;
      if (end <= from + kSame)
        [kept addObject: subtitle];
      else if (start >= to - kSame)
        {
          VESubtitle *moved = [[subtitle copy] autorelease];
          moved.startTime = start + by;
          moved.endTime = end + by;
          [kept addObject: moved];
        }
      else if (start < from && end > to && joins)
        keep(subtitle, start, end + by);
      else
        {
          NSUInteger count = [kept count];
          keep(subtitle, start, from);
          VESubtitle *rest = [[subtitle copy] autorelease];
          if ([kept count] > count)
            rest.uniqueID = [[NSUUID UUID] UUIDString];
          keep(rest, to + by, end + by);
        }
    }
  [_project setSubtitles: kept];
}

/* The range says what becomes of them, also where no picture is, where two
 * overlap and where a gap takes the place of the pictures. */
- (void)moveNotes:(VENoteTies *)ties
{
  (void)ties;
  [self cutSubtitles];
  if (!_closesGap)
    return;
  for (VETimelineMarker *marker in _timeline.markers)
    if (marker.time >= _to - kSame)
      marker.time = MAX(_from, marker.time + _movedBy);
    else if (marker.time > _from)
      marker.time = _from;
}

#pragma mark - Command

- (BOOL)perform
{
  _movedBy = [self cutStoryline];
  for (VETrack *track in _timeline.tracks)
    if (track != _timeline.mainTrack)
      [self cutTrack: track movingBy: _movedBy];
  return YES;
}

@end
