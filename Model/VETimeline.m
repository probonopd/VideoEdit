/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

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
      _markers = [[NSMutableArray alloc] init];
    }
  return self;
}

- (NSArray<VETrack *> *)tracks
{
  return _tracks;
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
  for (VETrack *t in [_tracks reverseObjectEnumerator])
    {
      if (t.kind == VETrackKindOverlay)
        [order addObject: t];
    }
  const VETrackKind below[] = {
    VETrackKindMain, VETrackKindMusic, VETrackKindTitles
  };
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

- (void)appendClipsToMain:(NSArray<VEClip *> *)clips
{
  VETrack *main = [self mainTrack];
  if (main == nil || clips == nil)
    return;
  double cursor = [main lastClipEnd];
  for (VEClip *c in clips)
    {
      c.timelineStart = cursor;
      cursor += [c timelineDuration];
      [main addClip: c];
    }
}

- (void)insertClipsIntoMain:(NSArray<VEClip *> *)clips
                     atTime:(double)time
{
  VETrack *main = [self mainTrack];
  if (main == nil || clips == nil || [clips count] == 0)
    return;

  /* an empty storyline starts at zero no matter where the drop happened */
  double insertAt = time;
  if ([main.clips count] == 0)
    {
      insertAt = 0.0;
    }
  else
    {
      /* landing inside an existing clip would overlap it; snapping to the
       * clip's end keeps the primary line gap-free and overlap-free */
      for (VEClip *existing in main.clips)
        {
          double s = existing.timelineStart;
          double e = existing.timelineEnd;
          if (s < insertAt - VEEps && insertAt < e - VEEps)
            {
              insertAt = e;
              break;
            }
        }
    }

  double insertedDuration = 0.0;
  for (VEClip *c in clips)
    insertedDuration += [c timelineDuration];

  for (VEClip *existing in main.clips)
    {
      if (existing.timelineStart >= insertAt - VEEps)
        existing.timelineStart += insertedDuration;
    }

  double cursor = insertAt;
  for (VEClip *c in clips)
    {
      c.timelineStart = cursor;
      cursor += [c timelineDuration];
      [main addClip: c];
    }
}

- (BOOL)removeClipsClosingGap:(NSArray<NSString *> *)clipIDs
{
  VETrack *main = [self mainTrack];
  if (main == nil || clipIDs == nil || [clipIDs count] == 0)
    return NO;

  NSMutableArray *removed = [NSMutableArray array];
  NSMutableSet *removedIDs = [NSMutableSet set];
  for (NSString *cid in clipIDs)
    {
      VEClip *c = [self clipWithID: cid];
      if (c == nil)
        return NO;   /* unknown id: refuse the whole operation */
      if (c != nil && [main.clips containsObject: c] == NO)
        return NO;   /* non-main clips must not close gaps */
      if ([removedIDs containsObject: cid])
        continue;
      [removed addObject: c];
      [removedIDs addObject: cid];
    }
  if ([removed count] == 0)
    return NO;

  /* slide each survivor left by the total length removed before it */
  for (VEClip *survivor in main.clips)
    {
      if ([removed containsObject: survivor])
        continue;
      double shift = 0.0;
      for (VEClip *r in removed)
        {
          double rend = r.timelineEnd;
          if (rend <= survivor.timelineStart + VEEps)
            shift += r.timelineEnd - r.timelineStart;
        }
      survivor.timelineStart -= shift;
    }

  for (VEClip *r in removed)
    [main removeClip: r];

  return YES;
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

  double cutSourceTime = [left sourceTimeAtTimelineTime: time];

  VETrack *track = [self trackOfClip: left];

  VEClip *right = [left copy];
  right.uniqueID = [[NSUUID UUID] UUIDString];
  right.timelineStart = time;
  right.sourceIn = cutSourceTime;

  left.sourceOut = cutSourceTime;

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

- (void)addTransition:(VETransitionModel *)transition
                toClip:(NSString *)clipID
            atBoundary:(VETransitionEdge)edge
{
  if (transition == nil || clipID == nil)
    return;

  VEClip *clip = [self clipWithID: clipID];
  if (clip == nil)
    return;

  if (edge == VETransitionEdgeIn)
    {
      [transition retain];
      [clip.transitionIn release];
      clip.transitionIn = transition;
    }
  else
    {
      [transition retain];
      [clip.transitionOut release];
      clip.transitionOut = transition;
    }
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
      for (VEClip *c in t.clips)
        {
          if ([c.uniqueID isEqualToString: clipID])
            return c;
        }
    }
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
              [VETrack trackWithSerializedRepresentation: td]];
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
        }
      NSArray *markerDicts = dict[@"markers"];
      if ([markerDicts isKindOfClass: [NSArray class]])
        {
          for (NSDictionary *md in markerDicts)
            {
              VETimelineMarker *marker = [VETimelineMarker markerWithSerializedRepresentation: md];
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
    [copiedTracks addObject: [t copyWithZone: zone]];
  [copy setTrackList: copiedTracks];
  for (VETimelineMarker *m in _markers)
    [copy->_markers addObject: [m copyWithZone: zone]];
  return copy;
}

@end
