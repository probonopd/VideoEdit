/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VENumberText.h"
#import "VETimeline.h"

/* Splits leaving both halves at least this long keeps users from creating
 * ungrabbable sliver clips by accident. */
static const double VEMinSplitSegmentSeconds = 0.1;
static const double VEEps = 1e-9;

@interface VETimeline ()
- (void)setTrackList:(NSArray<VETrack *> *)tracks;
@end

@implementation VETimeline
{
  NSArray<VETrack *> *_tracks;
  NSMutableArray<VETimelineMarker *> *_markers;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      VETrack *overlay = [[VETrack alloc] init];
      overlay.kind = VETrackKindOverlay;
      overlay.mediaType = VETrackMediaTypeVideo;
      overlay.trackIndex = 0;
      VETrack *main = [[VETrack alloc] init];
      main.kind = VETrackKindMain;
      main.mediaType = VETrackMediaTypeVideo;
      main.trackIndex = 1;
      VETrack *music = [[VETrack alloc] init];
      music.kind = VETrackKindMusic;
      music.mediaType = VETrackMediaTypeAudio;
      music.trackIndex = 2;
      VETrack *titles = [[VETrack alloc] init];
      titles.kind = VETrackKindTitles;
      titles.mediaType = VETrackMediaTypeVideo;
      titles.trackIndex = 3;
      _tracks = [@[ overlay, main, music, titles ] copy];
      /* The array holds them now. */
      [overlay release];
      [main release];
      [music release];
      [titles release];
      _markers = [[NSMutableArray alloc] init];
    }
  return self;
}

- (double)mediaLengthOfClip:(VEClip *)clip
{
  return [_owner mediaLengthOfClip: clip];
}

- (NSArray<VETrack *> *)tracks
{
  return _tracks;
}

- (void)dealloc
{
  [_tracks release];
  [_markers release];
  [super dealloc];
}

- (VETrack *)trackForKind:(VETrackKind)kind
{
  for (VETrack *t in _tracks)
    {
      if (t.kind == kind)
        return t;
    }
  return nil;
}

/* trackIndex mirrors the array position so it stays meaningful whatever
 * was added or removed before. */
- (void)setTrackList:(NSArray<VETrack *> *)tracks
{
  NSArray *old = _tracks;
  _tracks = [tracks copy];
  [old release];
  NSInteger index = 0;
  for (VETrack *t in _tracks)
    t.trackIndex = index++;
}

- (VETrack *)trackWithID:(NSString *)trackID
{
  if (trackID == nil)
    return nil;
  for (VETrack *t in _tracks)
    {
      if ([t.uniqueID isEqualToString: trackID])
        return t;
    }
  return nil;
}

- (NSArray<VETrack *> *)tracksInDisplayOrder
{
  NSMutableArray *order = [NSMutableArray arrayWithCapacity: [_tracks count]];
  const VETrackKind layers[] = { VETrackKindTitles, VETrackKindOverlay };
  for (NSUInteger i = 0; i < sizeof(layers) / sizeof(layers[0]); i++)
    {
      for (VETrack *t in [_tracks reverseObjectEnumerator])
        {
          if (t.kind == layers[i])
            {
              [order addObject: t];
            }
        }
    }
  const VETrackKind below[] = { VETrackKindMain, VETrackKindMusic };
  for (NSUInteger i = 0; i < sizeof(below) / sizeof(below[0]); i++)
    {
      for (VETrack *t in _tracks)
        {
          if (t.kind == below[i])
            [order addObject: t];
        }
    }
  return order;
}

- (NSString *)nameForTrack:(VETrack *)track
{
  if (track == nil || [_tracks indexOfObjectIdenticalTo: track] == NSNotFound)
    [NSException raise: NSInvalidArgumentException
                format: @"Track %@ is not part of this timeline",
                        track.uniqueID];

  NSUInteger mainTracks = 0;
  NSUInteger sameKindBefore = 0;
  BOOL reached = NO;
  for (VETrack *t in _tracks)
    {
      if (t.kind == VETrackKindMain)
        mainTracks++;
      if (t == track)
        reached = YES;
      else if (!reached && t.kind == track.kind)
        sameKindBefore++;
    }

  switch (track.kind)
    {
      case VETrackKindMain:
        return [NSString stringWithFormat: @"V%lu",
                         (unsigned long) (sameKindBefore + 1)];
      case VETrackKindOverlay:
        return [NSString stringWithFormat: @"V%lu",
                         (unsigned long) (mainTracks + sameKindBefore + 1)];
      case VETrackKindMusic:
        return [NSString stringWithFormat: @"A%lu",
                         (unsigned long) (sameKindBefore + 1)];
      case VETrackKindTitles:
        return [NSString stringWithFormat: @"T%lu",
                         (unsigned long) (sameKindBefore + 1)];
    }
  [NSException raise: NSInternalInconsistencyException
              format: @"Unknown track kind %ld", (long) track.kind];
  return nil;
}

- (VETrack *)addTrackOfKind:(VETrackKind)kind
                    mediaType:(VETrackMediaType)mediaType
{
  VETrack *track = [[[VETrack alloc] init] autorelease];
  track.kind = kind;
  track.mediaType = mediaType;
  [self addTrack: track];
  return track;
}

- (void)addTrack:(VETrack *)track
{
  [self insertTrack: track atIndex: [_tracks count]];
}

- (void)insertTrack:(VETrack *)track atIndex:(NSUInteger)index
{
  NSMutableArray *list = [NSMutableArray arrayWithArray: _tracks];
  [list insertObject: track atIndex: index];
  [self setTrackList: list];
}

- (BOOL)canRemoveTrack:(VETrack *)track
{
  if (track == nil || track == [self mainTrack]
      || [_tracks indexOfObjectIdenticalTo: track] == NSNotFound)
    return NO;
  for (VETrack *t in _tracks)
    {
      if (t != track && t.kind == track.kind)
        return YES;
    }
  return NO;
}

- (void)removeTrack:(VETrack *)track
{
  if (track == nil)
    return;
  NSMutableArray *list = [NSMutableArray arrayWithArray: _tracks];
  [list removeObjectIdenticalTo: track];
  [self setTrackList: list];
}

- (VETrack *)mainTrack
{
  return [self trackForKind: VETrackKindMain];
}

#pragma mark - Storyline layout

/* The track keeps its array sorted only when clips are added, and with
 * overlapping transitions a time can belong to two clips, so the storyline
 * order is read from the start times once and then carried explicitly. */
- (NSArray<VEClip *> *)mainClipsInOrder
{
  /* Mostly they are in order already, and then sorting gives the same
   * list. Looking is cheap; sorting a thousand clips for every clip the
   * inspector or the engine asks about was not. */
  NSArray<VEClip *> *clips = [self mainTrack].clips;
  NSUInteger count = [clips count];
  BOOL inOrder = YES;
  double before = -HUGE_VAL;
  for (NSUInteger i = 0; inOrder && i < count; i++)
    {
      double start = ((VEClip *)clips[i]).timelineStart;
      inOrder = start >= before;
      before = start;
    }
  if (inOrder)
    return clips;
  return [clips
           sortedArrayWithOptions: NSSortStable
                  usingComparator: ^NSComparisonResult(VEClip *a, VEClip *b) {
    if (a.timelineStart < b.timelineStart - VEEps)
      return NSOrderedAscending;
    if (a.timelineStart > b.timelineStart + VEEps)
      return NSOrderedDescending;
    return NSOrderedSame;
  }];
}

/* Only dissolves and wipes overlap, and never by more than half of either
 * clip, so the overlaps at both ends of a clip always fit into it. */
static double OverlapBetween(VEClip *left, VEClip *right)
{
  VETransitionModel *transition = left.transitionOut;
  if (right == nil || transition == nil || ![transition overlapsClips])
    return 0.0;
  double limit =
    MIN([left timelineDuration], [right timelineDuration]) / 2.0;
  return MAX(0.0, MIN(transition.durationSeconds, limit));
}

/* The storyline is magnetic: it starts at zero, has no gaps, and each
 * clip starts where the previous one ends minus their overlap. */
- (void)packMainTrackInOrder:(NSArray<VEClip *> *)order
{
  VETrack *main = [self mainTrack];
  if (main == nil)
    return;
  [order retain];
  [main removeAllClips];
  double cursor = 0.0;
  NSUInteger count = [order count];
  for (NSUInteger i = 0; i < count; i++)
    {
      VEClip *clip = order[i];
      VEClip *next = i + 1 < count ? order[i + 1] : nil;
      /* Only the beginning of the film has a transition of its own; a clip
       * that got another one before it begins with that one's. */
      if (i > 0)
        clip.transitionIn = nil;
      clip.timelineStart = cursor;
      [main addClip: clip];
      cursor = clip.timelineEnd - OverlapBetween(clip, next);
    }
  [order release];
}

/* Projects written before each boundary had one owner can hold a
 * transition on an inner clip's incoming slot. It belongs to the previous
 * clip's outgoing slot now, which wins where both were set. */
- (void)adoptIncomingTransitionsOnStoryline
{
  NSArray<VEClip *> *order = [self mainClipsInOrder];
  for (NSUInteger i = 1; i < [order count]; i++)
    {
      VEClip *clip = order[i];
      VEClip *previous = order[i - 1];
      if (clip.transitionIn == nil)
        continue;
      if (previous.transitionOut == nil)
        previous.transitionOut = clip.transitionIn;
      clip.transitionIn = nil;
    }
  [self packMainTrackInOrder: order];
}

- (void)packMainTrack
{
  [self packMainTrackInOrder: [self mainClipsInOrder]];
}

- (VEClip *)clipBefore:(VEClip *)clip
{
  NSArray<VEClip *> *order = [self mainClipsInOrder];
  NSUInteger index = [order indexOfObjectIdenticalTo: clip];
  if (index == NSNotFound || index == 0)
    return nil;
  return order[index - 1];
}

- (VETransitionModel *)transitionBeforeClip:(VEClip *)clip
{
  VEClip *previous = [self clipBefore: clip];
  return previous != nil ? previous.transitionOut : clip.transitionIn;
}

- (double)overlapAfterClip:(VEClip *)clip
{
  NSArray<VEClip *> *order = [self mainClipsInOrder];
  NSUInteger index = [order indexOfObjectIdenticalTo: clip];
  if (index == NSNotFound || index + 1 >= [order count])
    return 0.0;
  return OverlapBetween(clip, order[index + 1]);
}

- (double)playedLengthOfTransitionAtEdge:(VETransitionEdge)edge
                                  ofClip:(VEClip *)clip
{
  BOOL begins = edge == VETransitionEdgeIn;
  VEClip *left = begins ? [self clipBefore: clip] : clip;
  if (begins && left != nil)
    return [self playedLengthOfTransitionAtEdge: VETransitionEdgeOut
                                         ofClip: left];
  VETransitionModel *transition =
    begins ? clip.transitionIn : clip.transitionOut;
  if (transition == nil
      || [transition.transitionID isEqualToString: VETransitionCut])
    return 0.0;
  double set = transition.durationSeconds;
  double length = [clip timelineDuration];
  NSArray<VEClip *> *order = [self mainClipsInOrder];
  NSUInteger index = [order indexOfObjectIdenticalTo: clip];
  /* Elsewhere it lies on the clip alone. */
  if (index == NSNotFound)
    return MIN(set, length);
  if (begins || index + 1 == [order count])
    return MIN(set, length / 2.0);
  VEClip *next = order[index + 1];
  if ([transition overlapsClips])
    return OverlapBetween(clip, next);
  /* A dip lies half on either side of the cut. */
  return MIN(set, MIN(length, [next timelineDuration]));
}

- (NSString *)noteOnTransitionAtEdge:(VETransitionEdge)edge
                              ofClip:(VEClip *)clip
{
  VETransitionModel *transition = edge == VETransitionEdgeIn
    ? [self transitionBeforeClip: clip] : clip.transitionOut;
  double played = [self playedLengthOfTransitionAtEdge: edge ofClip: clip];
  if (played <= 0.0 || played > transition.durationSeconds - 1e-6)
    return nil;
  return [VENumberText stringWithFormat:
    _(@"Plays for %.2f s instead of %.2f s, because a clip is too short for it."),
    played, transition.durationSeconds];
}

- (void)appendClipsToMain:(NSArray<VEClip *> *)clips
{
  if ([self mainTrack] == nil || clips == nil)
    return;
  [self packMainTrackInOrder:
    [[self mainClipsInOrder] arrayByAddingObjectsFromArray: clips]];
}

- (void)insertClipsIntoMain:(NSArray<VEClip *> *)clips
                     atTime:(double)time
{
  if ([self mainTrack] == nil || clips == nil || [clips count] == 0)
    return;

  /* A time inside a clip means after that clip, so an insert never splits
   * a clip and never lands inside an overlap. */
  NSArray<VEClip *> *order = [self mainClipsInOrder];
  NSUInteger index = [order count];
  for (NSUInteger i = 0; i < [order count]; i++)
    {
      VEClip *existing = order[i];
      if (time <= existing.timelineStart + VEEps)
        {
          index = i;
          break;
        }
      if (time < existing.timelineEnd - VEEps)
        {
          index = i + 1;
          break;
        }
    }

  [self insertClipsIntoMain: clips atIndex: index];
}

- (void)insertClipsIntoMain:(NSArray<VEClip *> *)clips
                    atIndex:(NSUInteger)index
{
  NSMutableArray<VEClip *> *newOrder =
    [NSMutableArray arrayWithArray: [self mainClipsInOrder]];
  [newOrder replaceObjectsInRange: NSMakeRange(index, 0)
             withObjectsFromArray: clips];
  [self packMainTrackInOrder: newOrder];
}

- (NSArray<VEClip *> *)storylineWithoutClips:(NSArray<VEClip *> *)moved
{
  NSMutableArray<VEClip *> *order =
    [NSMutableArray arrayWithArray: [self mainClipsInOrder]];
  for (VEClip *clip in moved)
    [order removeObjectIdenticalTo: clip];
  return order;
}

- (NSUInteger)storylineIndexNearestTime:(double)time
                           withoutClips:(NSArray<VEClip *> *)moved
{
  NSArray<VEClip *> *order = [self storylineWithoutClips: moved];
  NSUInteger count = [order count];
  double cursor = 0.0;
  for (NSUInteger i = 0; i < count; i++)
    {
      double length = [order[i] timelineDuration];
      if (time < cursor + length / 2.0)
        return i;
      cursor += length
        - OverlapBetween(order[i], i + 1 < count ? order[i + 1] : nil);
    }
  return count;
}

- (NSUInteger)storylineIndexForClips:(NSArray<VEClip *> *)moved
                              heldBy:(VEClip *)held
                              atTime:(double)time
{
  for (VEClip *clip in moved)
    {
      if (clip == held)
        break;
      time -= [clip timelineDuration];
    }
  return [self storylineIndexNearestTime: time withoutClips: moved];
}

- (double)timeOfStorylineIndex:(NSUInteger)index
                  withoutClips:(NSArray<VEClip *> *)moved
{
  /* Right after what stays before it; a clip that would go back to its
   * old neighbours is therefore marked where it is. */
  NSArray<VEClip *> *order = [self storylineWithoutClips: moved];
  if (index == 0)
    return 0.0;
  NSArray<VEClip *> *now = [self mainClipsInOrder];
  NSUInteger next = [now indexOfObjectIdenticalTo: order[index - 1]] + 1;
  return next < [now count] ? now[next].timelineStart
                            : [[now lastObject] timelineEnd];
}

- (void)insertClipsIntoMain:(NSArray<VEClip *> *)clips
                  afterClip:(VEClip *)clip
{
  NSMutableArray<VEClip *> *order =
    [NSMutableArray arrayWithArray: [self mainClipsInOrder]];
  NSUInteger index = [order indexOfObjectIdenticalTo: clip];
  if (index == NSNotFound || clips == nil)
    return;
  [order replaceObjectsInRange: NSMakeRange(index + 1, 0)
          withObjectsFromArray: clips];
  [self packMainTrackInOrder: order];
}

- (BOOL)removeClipsClosingGap:(NSArray<NSString *> *)clipIDs
{
  VETrack *main = [self mainTrack];
  if (main == nil || clipIDs == nil || [clipIDs count] == 0)
    return NO;

  NSArray<VEClip *> *order = [self mainClipsInOrder];
  NSMutableArray<VEClip *> *removed = [NSMutableArray array];
  for (NSString *cid in clipIDs)
    {
      VEClip *c = [self clipWithID: cid];
      if (c == nil)
        return NO;   /* unknown id: refuse the whole operation */
      if ([order indexOfObjectIdenticalTo: c] == NSNotFound)
        return NO;   /* non-main clips must not close gaps */
      if ([removed indexOfObjectIdenticalTo: c] == NSNotFound)
        [removed addObject: c];
    }

  NSMutableArray<VEClip *> *survivors = [NSMutableArray arrayWithArray: order];
  [survivors removeObjectsInArray: removed];
  [self packMainTrackInOrder: survivors];
  return YES;
}

static NSDictionary *PayloadWithout(NSDictionary *payload, NSString *key)
{
  NSMutableDictionary *rest =
    [NSMutableDictionary dictionaryWithDictionary: payload];
  [rest removeObjectForKey: key];
  return rest;
}

- (NSString *)splitClipWithID:(NSString *)clipID
                       atTime:(double)time
{
  VEClip *left = [self clipWithID: clipID];
  if (left == nil)
    return nil;

  double start = left.timelineStart;
  double end = left.timelineEnd;
  if (time <= start + VEMinSplitSegmentSeconds
      || time >= end - VEMinSplitSegmentSeconds)
    return nil;

  VETrack *track = [self trackOfClip: left];

  /* Before there are two of them, so that both know the whole of it. */
  if (left.autoMotionPreset != VEAutoMotionPresetNone
      || [left.titlePayload[VETitleAnimationDurationKey] doubleValue] > 0.0)
    [left fixMotion];
  VEClip *right = [[left copy] autorelease];
  right.uniqueID = [[NSUUID UUID] UUIDString];
  [right setTimelineStartTime: time];
  [left setTimelineEndTime: time];
  /* The cut itself is plain: how the clip begins stays with the left half
   * and how it ends moves to the right one, for transitions and fades. */
  right.transitionIn = nil;
  right.fadeInSeconds = 0.0;
  right.opacityFadeInDuration = 0.0;
  left.transitionOut = nil;
  left.fadeOutSeconds = 0.0;
  left.opacityFadeOutDuration = 0.0;
  if ([left isTitleClip])
    {
      right.titlePayload =
        PayloadWithout(right.titlePayload, VETitleFadeInSecondsKey);
      left.titlePayload =
        PayloadWithout(left.titlePayload, VETitleFadeOutSecondsKey);
    }

  if (track == [self mainTrack])
    {
      NSMutableArray<VEClip *> *order =
        [NSMutableArray arrayWithArray: [self mainClipsInOrder]];
      [order insertObject: right
                  atIndex: [order indexOfObjectIdenticalTo: left] + 1];
      [self packMainTrackInOrder: order];
    }
  else
    [track addClip: right];
  return right.uniqueID;
}

- (VETrack *)trackOfClip:(VEClip *)clip
{
  for (VETrack *t in _tracks)
    {
      if ([[t clips] containsObject: clip])
        return t;
    }
  return nil;
}

- (BOOL)moveClipWithID:(NSString *)clipID
                 toTime:(double)time
                inTrack:(VETrackKind)destKind
{
  return [self moveClipWithID: clipID
                       toTime: time
                      toTrack: [self trackForKind: destKind]];
}

- (BOOL)moveClipWithID:(NSString *)clipID
                 toTime:(double)time
                toTrack:(VETrack *)destination
{
  VEClip *clip = [self clipWithID: clipID];
  if (clip == nil || destination == nil)
    return NO;
  if ([_tracks indexOfObjectIdenticalTo: destination] == NSNotFound)
    return NO;

  /* primary positions derive from the storyline primitives above */
  VETrack *source = [self trackOfClip: clip];
  if (source.kind == VETrackKindMain || destination.kind == VETrackKindMain)
    return NO;

  [clip retain];
  [source removeClip: clip];
  clip.timelineStart = time;
  [destination addClip: clip];
  [clip release];
  return YES;
}

- (BOOL)dropClipWithID:(NSString *)clipID
{
  VEClip *clip = [self clipWithID: clipID];
  if (clip == nil)
    return NO;
  VETrack *t = [self trackOfClip: clip];
  [t removeClip: clip];
  return YES;
}

- (NSArray<VEClip *> *)clipsInTimeRange:(VETimeRange *)range
                            acrossTracks:(BOOL)acrossTracks
{
  NSMutableArray *out = [NSMutableArray array];
  for (VETrack *t in _tracks)
    {
      if (!acrossTracks && t.kind != VETrackKindMain)
        continue;
      [out addObjectsFromArray: [t clipsInTimeRange: range]];
    }
  return out;
}

- (VEClip *)clipWithID:(NSString *)clipID
{
  if (clipID == nil)
    return nil;
  for (VETrack *t in _tracks)
    {
      VEClip *c = [t clipWithID: clipID];
      if (c != nil)
        return c;
    }
  return nil;
}

- (VETrack *)trackContainingClipID:(NSString *)clipID
{
  if (clipID == nil)
    return nil;
  for (VETrack *track in _tracks)
    if ([track clipWithID: clipID] != nil)
      return track;
  return nil;
}

- (NSArray<VEClip *> *)allClips
{
  NSMutableArray *out = [NSMutableArray array];
  for (VETrack *t in _tracks)
    [out addObjectsFromArray: t.clips];
  return out;
}

- (double)totalDuration
{
  double end = 0.0;
  for (VETrack *t in _tracks)
    {
      double trackEnd = [t lastClipEnd];
      if (trackEnd > end)
        end = trackEnd;
    }
  return end;
}

#pragma mark - Markers

- (NSArray<VETimelineMarker *> *)markers
{
  return _markers;
}

- (void)addMarker:(VETimelineMarker *)marker
{
  if (marker == nil)
    return;
  [_markers addObject: marker];
}

- (void)removeMarkerAtTime:(double)time
{
  VETimelineMarker *found = nil;
  for (VETimelineMarker *m in _markers)
    {
      if (fabs(m.time - time) < 1e-6)
        {
          found = m;
          break;
        }
    }
  if (found != nil)
    [_markers removeObject: found];
}

- (VETimelineMarker *)markerAtTime:(double)time
{
  for (VETimelineMarker *m in _markers)
    {
      if (fabs(m.time - time) < 1e-6)
        return m;
    }
  return nil;
}

/* A marker the playhead sits on is neither before nor after it, so the
 * comparisons keep a frame's worth of distance. */
static const double kMarkerTimeSlack = 1e-6;

- (NSArray<VETimelineMarker *> *)markersInTimeOrder
{
  return [_markers sortedArrayUsingComparator:
    ^NSComparisonResult(VETimelineMarker *a, VETimelineMarker *b) {
      if (a.time < b.time)
        return NSOrderedAscending;
      if (a.time > b.time)
        return NSOrderedDescending;
      return NSOrderedSame;
    }];
}

- (VETimelineMarker *)markerAfterTime:(double)time
{
  for (VETimelineMarker *m in [self markersInTimeOrder])
    {
      if (m.time > time + kMarkerTimeSlack)
        return m;
    }
  return nil;
}

- (VETimelineMarker *)markerBeforeTime:(double)time
{
  VETimelineMarker *previous = nil;
  for (VETimelineMarker *m in [self markersInTimeOrder])
    {
      if (m.time < time - kMarkerTimeSlack)
        previous = m;
    }
  return previous;
}

- (void)removeMarkerWithID:(NSString *)markerID
{
  VETimelineMarker *marker = [self markerWithID: markerID];
  if (marker != nil)
    [_markers removeObject: marker];
}

- (VETimelineMarker *)markerWithID:(NSString *)markerID
{
  if (markerID == nil)
    return nil;
  for (VETimelineMarker *m in _markers)
    {
      if ([m.uniqueID isEqualToString: markerID])
        return m;
    }
  return nil;
}

+ (instancetype)timelineWithSerializedRepresentation:(NSDictionary *)dict
{
  VETimeline *tl = [[self alloc] init];
  if (dict != nil)
    {
      NSArray *trackDicts = dict[@"tracks"];
      if ([trackDicts count] > 0)
        {
          NSMutableArray *restored = [NSMutableArray array];
          for (NSDictionary *td in trackDicts)
            [restored addObject:
              [[VETrack trackWithSerializedRepresentation: td] autorelease]];
          /* The storyline primitives, the view and the engine rely on one
           * track of each kind; older projects may lack some. */
          for (VETrack *fallbackKind in tl->_tracks)
            {
              BOOL present = NO;
              for (VETrack *t in restored)
                {
                  if (t.kind == fallbackKind.kind)
                    {
                      present = YES;
                      break;
                    }
                }
              if (!present)
                [restored addObject: fallbackKind];
            }
          [tl setTrackList: restored];
          [tl adoptIncomingTransitionsOnStoryline];
        }
      NSArray *markerDicts = dict[@"markers"];
      if ([markerDicts isKindOfClass: [NSArray class]])
        {
          for (NSDictionary *md in markerDicts)
            {
              VETimelineMarker *marker = [[VETimelineMarker
                markerWithSerializedRepresentation: md] autorelease];
              if (marker != nil)
                [tl->_markers addObject: marker];
            }
        }
    }
  return tl;
}

- (NSDictionary *)serializedRepresentation
{
  NSMutableArray *out = [NSMutableArray arrayWithCapacity: [_tracks count]];
  for (VETrack *t in _tracks)
    [out addObject: [t serializedRepresentation]];
  NSMutableArray *markerOut = [NSMutableArray arrayWithCapacity: [_markers count]];
  for (VETimelineMarker *m in _markers)
    [markerOut addObject: [m serializedRepresentation]];
  return @{ @"tracks": out, @"markers": markerOut };
}

- (id)copyWithZone:(NSZone *)zone
{
  VETimeline *copy = [[VETimeline allocWithZone: zone] init];
  NSMutableArray *copiedTracks =
    [NSMutableArray arrayWithCapacity: [_tracks count]];
  for (VETrack *t in _tracks)
    [copiedTracks addObject: [[t copyWithZone: zone] autorelease]];
  [copy setTrackList: copiedTracks];
  for (VETimelineMarker *m in _markers)
    {
      VETimelineMarker *marker = [[m copyWithZone: zone] autorelease];
      marker.uniqueID = m.uniqueID;
      [copy->_markers addObject: marker];
    }
  return copy;
}

@end
