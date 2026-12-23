/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimeMap.h"

#import "VEClip.h"
#import "VETimeline.h"
#import "VETrack.h"

#include <math.h>

/* Times that are the same, after some arithmetic. */
static const double kSame = 1e-6;

/* What a clip was before the edit. */
@interface VETimePiece : NSObject
{
@public
  NSString *_clipID;
  NSString *_assetID;
  NSDictionary *_title;
  BOOL _frozen;
  BOOL _reversed;
  double _start;
  double _end;       /* where the next clip begins, if that is earlier */
  double _sourceIn;
  double _sourceOut;
  double _rate;
}
- (instancetype)initWithClip:(VEClip *)clip;
- (BOOL)showsSameAs:(VETimePiece *)other;
- (BOOL)isLike:(VETimePiece *)other;
- (double)timeOfSource:(double)source;
@end

@implementation VETimePiece

- (instancetype)initWithClip:(VEClip *)clip
{
  self = [super init];
  if (self != nil)
    {
      _clipID = [clip.uniqueID copy];
      _assetID = [clip.assetID copy];
      _title = clip.isTitleClip ? [clip.titlePayload copy] : nil;
      _frozen = clip.isFrozen;
      _reversed = clip.isReversed;
      _start = clip.timelineStart;
      _end = clip.timelineEnd;
      _sourceIn = clip.sourceIn;
      _sourceOut = clip.sourceOut;
      _rate = [clip mediaSecondsPerSecond];
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_assetID release];
  [_title release];
  [super dealloc];
}

- (BOOL)showsSameAs:(VETimePiece *)other
{
  if (_frozen != other->_frozen
      || (_frozen && fabs(_sourceIn - other->_sourceIn) > kSame))
    return NO;
  return _assetID != nil ? [_assetID isEqual: other->_assetID]
                         : other->_assetID == nil
                             && [_title isEqual: other->_title];
}

/* Shows the same part of the same media at the same speed. */
- (BOOL)isLike:(VETimePiece *)other
{
  return _sourceIn == other->_sourceIn && _sourceOut == other->_sourceOut
    && _rate == other->_rate && _reversed == other->_reversed
    && [self showsSameAs: other];
}

- (double)timeOfSource:(double)source
{
  return _start + (_reversed ? _sourceOut - source : source - _sourceIn) / _rate;
}

@end

/* A stretch of time before and after. */
typedef struct
{
  double from, to;
  double nowFrom, nowTo;
} VETimeStretch;

static int CompareStretches(const void *a, const void *b)
{
  double first = ((const VETimeStretch *)a)->from;
  double second = ((const VETimeStretch *)b)->from;
  return first < second ? -1 : first > second;
}

@implementation VETimeMap
{
  VETrack *_track;
  VETimeline *_timeline;
  NSSet<NSString *> *_others;
  NSMutableSet<NSString *> *_holders;
  NSArray<VETimePiece *> *_before;
  NSMutableSet<NSString *> *_oldIDs;
  NSMutableData *_stretches;
  double _oldEnd;
  double _newEnd;
  double _endOfLast;
  BOOL _usable;
}

- (instancetype)initWithTrack:(VETrack *)track
{
  return [self initWithTrack: track timeline: nil clips: track.clips];
}

- (instancetype)initWithClip:(VEClip *)clip inTimeline:(VETimeline *)timeline
                      besides:(NSSet<NSString *> *)clipIDs
{
  self = [self initWithTrack: nil timeline: timeline clips: @[ clip ]];
  if (self != nil)
    _others = [clipIDs retain];
  return self;
}

- (instancetype)initWithTrack:(VETrack *)track
                     timeline:(VETimeline *)timeline
                        clips:(NSArray<VEClip *> *)clips
{
  self = [super init];
  if (self != nil)
    {
      _track = [track retain];
      _timeline = [timeline retain];
      _holders = [NSMutableSet new];
      _before = [[self piecesOf: clips] retain];
      _oldIDs = [NSMutableSet new];
      for (VETimePiece *piece in _before)
        {
          _oldEnd = MAX(_oldEnd, piece->_end);
          [_oldIDs addObject: piece->_clipID];
        }
      /* In a transition the clip that comes has the time. */
      for (NSUInteger i = 0; i + 1 < [_before count]; i++)
        _before[i]->_end = MIN(_before[i]->_end, _before[i + 1]->_start);
      _stretches = [NSMutableData new];
    }
  return self;
}

- (void)dealloc
{
  [_track release];
  [_timeline release];
  [_others release];
  [_holders release];
  [_before release];
  [_oldIDs release];
  [_stretches release];
  [super dealloc];
}

- (NSArray<VETimePiece *> *)piecesOf:(NSArray<VEClip *> *)clips
{
  NSMutableArray<VETimePiece *> *pieces = [NSMutableArray array];
  for (VEClip *clip in clips)
    [pieces addObject: [[[VETimePiece alloc] initWithClip: clip] autorelease]];
  [pieces sortWithOptions: NSSortStable
          usingComparator: ^NSComparisonResult(VETimePiece *a, VETimePiece *b) {
    return [@(a->_start) compare: @(b->_start)];
  }];
  return pieces;
}

#pragma mark - Finding the moments again

- (void)addStretchFrom:(double)from to:(double)to
                    now:(double)nowFrom to:(double)nowTo
{
  VETimeStretch stretch = { from, to, nowFrom, nowTo };
  [_stretches appendBytes: &stretch length: sizeof(stretch)];
}

/* What a piece of today shows of what is still missing of an old one. The
 * parts that are missing afterwards are in the list. */
- (void)findIn:(VETimePiece *)now of:(VETimePiece *)old
       missing:(NSMutableArray<NSArray<NSNumber *> *> *)missing
{
  BOOL still = old->_frozen || now->_frozen || ![old showsSameAs: now];
  NSMutableArray<NSArray<NSNumber *> *> *left = [NSMutableArray array];
  for (NSArray<NSNumber *> *part in missing)
    {
      double from = [part[0] doubleValue], to = [part[1] doubleValue];
      double a, b, nowA, nowB;
      if (still)
        {
          /* The same picture all the time, or another one in its place. */
          BOOL sameClip = [now->_clipID isEqualToString: old->_clipID];
          double offset = sameClip ? from - old->_start : 0.0;
          a = from;
          b = MIN(to, from + (now->_end - now->_start) - offset);
          nowA = now->_start + offset;
          nowB = nowA + (b - a);
        }
      else
        {
          double first = [old timeOfSource: now->_sourceIn];
          double last = [old timeOfSource: now->_sourceOut];
          a = MAX(from, MIN(first, last));
          b = MIN(to, MAX(first, last));
          double (^place)(double) = ^double(double time) {
            double played = (time - old->_start) * old->_rate;
            return [now timeOfSource: old->_reversed ? old->_sourceOut - played
                                                     : old->_sourceIn + played];
          };
          nowA = place(a);
          nowB = place(b);
        }
      if (b - a <= kSame)
        {
          [left addObject: part];
          continue;
        }
      [self addStretchFrom: a to: b now: nowA to: nowB];
      [_holders addObject: now->_clipID];
      if (fabs(b - _oldEnd) < kSame)
        _endOfLast = now->_end;
      if (a - from > kSame)
        [left addObject: @[ @(from), @(a) ]];
      if (to - b > kSame)
        [left addObject: @[ @(b), @(to) ]];
    }
  [missing setArray: left];
}

- (void)sortStretches
{
  qsort([_stretches mutableBytes], [self count], sizeof(VETimeStretch),
        CompareStretches);
}

- (NSUInteger)count
{
  return [_stretches length] / sizeof(VETimeStretch);
}

- (NSArray<VEClip *> *)possibleParts
{
  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (VEClip *clip in [_timeline allClips])
    if (![_others containsObject: clip.uniqueID]
        || [_oldIDs containsObject: clip.uniqueID])
      [clips addObject: clip];
  return clips;
}

- (void)update
{
  [_stretches setLength: 0];
  [_holders removeAllObjects];
  NSArray<VETimePiece *> *pieces =
    [self piecesOf: _track != nil ? _track.clips : [self possibleParts]];
  _usable = [_before count] > 0 && [pieces count] > 0;
  _newEnd = 0.0;
  _endOfLast = NAN;
  NSMutableDictionary<NSString *, VETimePiece *> *byID =
    [NSMutableDictionary dictionary];
  for (VETimePiece *piece in pieces)
    {
      byID[piece->_clipID] = piece;
      _newEnd = MAX(_newEnd, piece->_end);
    }
  /* Clips that are new can be parts of the old ones. A copy of one that is
   * still there finds nothing that is missing. */
  NSMutableArray<VETimePiece *> *fresh = [NSMutableArray array];
  for (VETimePiece *piece in pieces)
    if (![_oldIDs containsObject: piece->_clipID])
      [fresh addObject: piece];

  for (VETimePiece *old in _before)
    {
      if (old->_end - old->_start <= kSame)
        continue;
      VETimePiece *same = byID[old->_clipID];
      /* Most clips are as they were, at most somewhere else. */
      if (same != nil && [old isLike: same])
        {
          double by = same->_start - old->_start;
          [self addStretchFrom: old->_start to: old->_end
                           now: old->_start + by to: old->_end + by];
          [_holders addObject: same->_clipID];
          if (fabs(old->_end - _oldEnd) < kSame)
            _endOfLast = same->_end;
          continue;
        }
      NSMutableArray<NSArray<NSNumber *> *> *missing =
        [NSMutableArray arrayWithObject: @[ @(old->_start), @(old->_end) ]];
      if (same != nil)
        [self findIn: same of: old missing: missing];
      for (VETimePiece *piece in fresh)
        if ([missing count] > 0 && [old showsSameAs: piece])
          [self findIn: piece of: old missing: missing];
    }
  [self sortStretches];
  if (_track != nil)
    [self fillWhatWasReplaced];
}

- (BOOL)holdsClipWithID:(NSString *)clipID
{
  return [_holders containsObject: clipID];
}

/* Nothing around a hole moved: something else is there now. */
- (void)fillWhatWasReplaced
{
  NSUInteger count = [self count];
  if (!_usable)
    return;
  NSMutableData *holes = [NSMutableData data];
  const VETimeStretch *s = [_stretches bytes];
  double from = 0.0, now = 0.0;
  for (NSUInteger i = 0; i <= count; i++)
    {
      double to = i < count ? s[i].from : _oldEnd;
      double nowTo = i < count ? s[i].nowFrom : _newEnd;
      if (to - from > kSame && fabs((to - from) - (nowTo - now)) < kSame)
        {
          VETimeStretch hole = { from, to, now, nowTo };
          [holes appendBytes: &hole length: sizeof(hole)];
        }
      if (i < count)
        {
          from = s[i].to;
          now = s[i].nowTo;
        }
    }
  if ([holes length] == 0)
    return;
  [_stretches appendData: holes];
  [self sortStretches];
}

#pragma mark - Asking

- (BOOL)isUsable
{
  return _usable;
}

- (BOOL)isGone
{
  return [_holders count] == 0;
}

- (double)timeNow:(double)time wasCut:(BOOL *)wasCut
{
  if (wasCut != NULL)
    *wasCut = NO;
  if (!_usable)
    {
      if (wasCut != NULL)
        *wasCut = [_before count] > 0;
      return time;
    }
  const VETimeStretch *s = [_stretches bytes];
  NSUInteger count = [self count];
  if (time >= _oldEnd - kSame)
    {
      double end = !isnan(_endOfLast) ? _endOfLast
        : count > 0 ? s[count - 1].nowTo : 0.0;
      return end + (time - _oldEnd);
    }
  for (NSUInteger i = 0; i < count; i++)
    if (time > s[i].from - kSame && time < s[i].to - kSame)
      {
        double part = MAX(0.0, time - s[i].from) / (s[i].to - s[i].from);
        return s[i].nowFrom + part * (s[i].nowTo - s[i].nowFrom);
      }
  /* The end of what is there is not cut yet. */
  if (wasCut != NULL)
    {
      *wasCut = YES;
      for (NSUInteger i = 0; i < count; i++)
        if (fabs(time - s[i].to) <= kSame)
          *wasCut = NO;
    }
  for (NSUInteger i = 0; i < count; i++)
    if (s[i].from >= time)
      return s[i].nowFrom;
  return count > 0 ? s[count - 1].nowTo : 0.0;
}

- (double)lengthNowFrom:(double)from to:(double)to
{
  if (!_usable)
    return to - from;
  const VETimeStretch *s = [_stretches bytes];
  double length = MAX(0.0, to - MAX(from, _oldEnd));
  for (NSUInteger i = 0; i < [self count]; i++)
    {
      double common = MIN(to, s[i].to) - MAX(from, s[i].from);
      if (common > 0.0)
        length += common * fabs(s[i].nowTo - s[i].nowFrom)
          / (s[i].to - s[i].from);
    }
  return length;
}

@end
