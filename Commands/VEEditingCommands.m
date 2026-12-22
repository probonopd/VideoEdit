/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEEditingCommands.h"
#import "VETrack.h"
#import "VETransitionModel.h"
#import "VEKeyframes.h"
#import "VETimelineMarker.h"

/* Tolerance shared by all boundary math so float dust from ripple shifts
 * cannot flip a validation verdict. */
static const double VEEps = 1e-9;

#pragma mark - shared helpers

static VETrack *TrackOfClip(VETimeline *timeline, VEClip *clip)
{
  for (VETrack *track in timeline.tracks)
    {
      if ([[track clips] containsObject:clip])
        return track;
    }
  return nil;
}

/* Every clip on every track but main whose position is at or after the
 * point a magnetic edit on main closed or opened a gap, moved by the
 * same amount: without this, a title or a piece of music placed to
 * match the picture is left behind at its old absolute time, and once
 * the picture has rippled it plays over the wrong footage. The cutoff
 * and delta are always the same ones the caller already worked out for
 * main's own clips, so a secondary clip shifts exactly as far as its
 * main-track neighbours do for the same edit. */
static void RippleOtherTracks(VETimeline *timeline, double atOrAfter,
                              double delta)
{
  for (VETrack *track in timeline.tracks)
    {
      if (track.kind == VETrackKindMain)
        continue;
      for (VEClip *c in track.clips)
        if (c.timelineStart >= atOrAfter - VEEps)
          c.timelineStart += delta;
    }
}

@implementation VELengthChange
{
  VETimeline *_timeline;
  /* By ID: undoing a removal puts copies of the clips back. */
  NSString *_clipID;
  NSString *_nextID;
  double _oldLength;
  double _oldFollowingStart;
  NSDictionary<NSString *, NSNumber *> *_starts;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline clip:(VEClip *)clip
{
  self = [super init];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clip.uniqueID copy];
      _oldLength = [clip timelineDuration];

      NSArray<VEClip *> *clips = TrackOfClip(timeline, clip).clips;
      NSUInteger index = [clips indexOfObjectIdenticalTo:clip];
      VEClip *next = nil;
      if (index != NSNotFound && index + 1 < [clips count])
        next = clips[index + 1];
      _nextID = [next.uniqueID copy];
      _oldFollowingStart = next != nil ? next.timelineStart
                                       : clip.timelineEnd;

      NSMutableDictionary *starts = [NSMutableDictionary dictionary];
      for (VEClip *c in [timeline allClips])
        starts[c.uniqueID] = @(c.timelineStart);
      _starts = [starts copy];
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_nextID release];
  [_starts release];
  [super dealloc];
}

- (void)moveFollowingClips
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil || fabs([clip timelineDuration] - _oldLength) < VEEps)
    return;

  VETrack *track = TrackOfClip(_timeline, clip);
  VEClip *next = [_timeline clipWithID:_nextID];
  if (track.kind == VETrackKindMain)
    {
      [_timeline packMainTrack];
      double start = next != nil ? next.timelineStart : clip.timelineEnd;
      RippleOtherTracks(_timeline, _oldFollowingStart,
                        start - _oldFollowingStart);
      return;
    }

  /* Clips that already lay over each other were put there on purpose. */
  double overrun = clip.timelineEnd - next.timelineStart;
  if (next == nil || overrun <= VEEps
      || clip.timelineStart + _oldLength > _oldFollowingStart + VEEps)
    return;
  for (VEClip *c in track.clips)
    if (c != clip && c.timelineStart >= _oldFollowingStart - VEEps)
      c.timelineStart += overrun;
}

- (void)restore
{
  for (VEClip *c in [_timeline allClips])
    {
      NSNumber *start = _starts[c.uniqueID];
      if (start != nil)
        c.timelineStart = [start doubleValue];
    }
}

@end

static NSArray<VEClip *> *DeepCopyClips(NSArray<VEClip *> *clips)
{
  NSMutableArray *out = [NSMutableArray arrayWithCapacity:[clips count]];
  for (VEClip *c in clips)
    [out addObject:[[c copy] autorelease]];
  return out;
}

/* Secondary tracks are free-positioned by design (SPEC 11); placing a
 * detached clip back is therefore plain track insertion, mirroring what
 * VETimeline itself does internally. */
static void PlaceClip(VEClip *clip, double time, VETrack *track)
{
  clip.timelineStart = time;
  [track addClip:clip];
}

/* Between two storyline clips a transition lives on the left clip's
 * outgoing slot, whichever of the two clips it is set from, so there is
 * only ever one transition per boundary. */
static VEClip *TransitionSlotOwner(VETimeline *timeline, VEClip *clip,
                                   VETransitionEdge *edge)
{
  if (*edge == VETransitionEdgeIn)
    {
      VEClip *previous = [timeline clipBefore:clip];
      if (previous != nil)
        {
          *edge = VETransitionEdgeOut;
          return previous;
        }
    }
  return clip;
}

static VETransitionModel *TransitionInSlot(VEClip *clip, VETransitionEdge edge)
{
  return edge == VETransitionEdgeIn ? clip.transitionIn : clip.transitionOut;
}

static void SetTransitionInSlot(VEClip *clip, VETransitionEdge edge,
                                VETransitionModel *transition)
{
  if (edge == VETransitionEdgeIn)
    clip.transitionIn = transition;
  else
    clip.transitionOut = transition;
}

static void RestoreKeyframes(VEKeyframes *live, VEKeyframes *snap)
{
  for (NSNumber *t in live.keyTimes)
    [live removeValueAtTime:t.doubleValue];
  for (NSNumber *t in snap.keyTimes)
    [live setValue:[snap valueAtTime:t.doubleValue]
                            atTime:t.doubleValue];
}

/* Puts one clip instance back to a full earlier state, including the
 * readonly collections that plain property assignment cannot reach. */
static void RestoreClipFields(VEClip *live, VEClip *snap)
{
  live.assetID = snap.assetID;
  live.titlePayload = snap.titlePayload;
  live.timelineStart = snap.timelineStart;
  live.sourceIn = snap.sourceIn;
  live.sourceOut = snap.sourceOut;
  live.speed = snap.speed;
  live.volume = snap.volume;
  live.muted = snap.muted;
  live.opacity = snap.opacity;

  [live.effects removeAllObjects];
  for (VEEffect *e in snap.effects)
    [live.effects addObject:[[e copy] autorelease]];
  live.transitionIn =
    snap.transitionIn != nil ? [[snap.transitionIn copy] autorelease] : nil;
  live.transitionOut =
    snap.transitionOut != nil ? [[snap.transitionOut copy] autorelease] : nil;

  RestoreKeyframes(live.volumeKeyframes, snap.volumeKeyframes);
  RestoreKeyframes(live.opacityKeyframes, snap.opacityKeyframes);
  RestoreKeyframes(live.positionXKeyframes, snap.positionXKeyframes);
  RestoreKeyframes(live.positionYKeyframes, snap.positionYKeyframes);
  RestoreKeyframes(live.scaleKeyframes, snap.scaleKeyframes);
  RestoreKeyframes(live.rotationKeyframes, snap.rotationKeyframes);
}

#pragma mark - VEAddClipsCommand

typedef NS_ENUM(NSInteger, VEAddClipsMode)
{
  VEAddClipsAppendToMain = 0,
  VEAddClipsInsertIntoMain,
  VEAddClipsSecondaryTrack
};

@implementation VEGroupCommand
{
  NSArray<VECommand *> *_commands;
}

- (instancetype)initWithName:(NSString *)name
                    commands:(NSArray<VECommand *> *)commands
{
  self = [super initWithName: name];
  if (self != nil)
    _commands = [commands copy];
  return self;
}

- (void)dealloc
{
  [_commands release];
  [super dealloc];
}

- (BOOL)execute
{
  if ([_commands count] == 0)
    return NO;
  NSMutableArray<VECommand *> *done = [NSMutableArray array];
  for (VECommand *command in _commands)
    {
      if (![command execute])
        {
          for (VECommand *executed in [done reverseObjectEnumerator])
            [executed undo];
          return NO;
        }
      [done addObject: command];
    }
  return YES;
}

- (void)undo
{
  for (VECommand *command in [_commands reverseObjectEnumerator])
    [command undo];
}

- (void)redo
{
  for (VECommand *command in _commands)
    [command redo];
}

@end

@implementation VEAddClipsCommand
{
  VETimeline *_timeline;
  NSArray<VEClip *> *_templates;
  VEAddClipsMode _mode;
  double _time;
  NSString *_trackID;
  NSArray<NSString *> *_addedIDs;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips
{
  return [self initWithTimeline:timeline clips:clips mode:VEAddClipsAppendToMain time:0.0 trackID:nil];
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips
                    insertAtTime:(double)time
{
  return [self initWithTimeline:timeline clips:clips mode:VEAddClipsInsertIntoMain time:time trackID:nil];
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips
                         onTrack:(VETrackKind)kind
                          atTime:(double)time
{
  return [self initWithTimeline:timeline
                          clips:clips
                  onTrackWithID:[timeline trackForKind:kind].uniqueID
                         atTime:time];
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips
                   onTrackWithID:(NSString *)trackID
                          atTime:(double)time
{
  return [self initWithTimeline:timeline clips:clips mode:VEAddClipsSecondaryTrack time:time trackID:trackID];
}

/* Templates are deep copies of the caller's clips: later caller-side
 * mutations must not leak into undo/redo replay. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips
                            mode:(VEAddClipsMode)mode
                            time:(double)time
                         trackID:(NSString *)trackID
{
  NSString *name = nil;
  switch (mode)
    {
      case VEAddClipsAppendToMain:
        name = @"Add Clips";
        break;
      case VEAddClipsInsertIntoMain:
        name = @"Insert Clips";
        break;
      case VEAddClipsSecondaryTrack:
        name = @"Add Overlay Clip";
        break;
    }
  self = [super initWithName:name];
  if (self != nil)
    {
      _timeline = timeline;
      _templates = [DeepCopyClips(clips ?: @[]) retain];
      _mode = mode;
      _time = time;
      _trackID = [trackID copy];
    }
  return self;
}

- (void)dealloc
{
  [_templates release];
  [_addedIDs release];
  [_trackID release];
  [super dealloc];
}

- (BOOL)isValid
{
  if (_timeline == nil || [_templates count] == 0)
    return NO;
  if (_mode == VEAddClipsSecondaryTrack)
    {
      VETrack *track = [_timeline trackWithID:_trackID];
      if (track == nil || track.kind == VETrackKindMain)
        return NO;
      if (_time < 0.0)
        return NO;
    }
  return YES;
}

/* Fresh copies per execution keep redo working even after undo detached
 * the previously added instances. */
- (BOOL)execute
{
  if ([self isValid] == NO)
    return NO;

  NSArray<VEClip *> *toAdd = DeepCopyClips(_templates);
  NSMutableArray *ids = [NSMutableArray array];
  for (VEClip *c in toAdd)
    [ids addObject:c.uniqueID];

  switch (_mode)
    {
      case VEAddClipsAppendToMain:
        [_timeline appendClipsToMain:toAdd];
        break;
      case VEAddClipsInsertIntoMain:
        [_timeline insertClipsIntoMain:toAdd atTime:_time];
        break;
      case VEAddClipsSecondaryTrack:
        {
          /* several clips dropped at once stack back to back from the
           * drop time, matching how the main-line modes behave */
          double cursor = _time;
          for (VEClip *c in toAdd)
            {
              PlaceClip(c, cursor, [_timeline trackWithID:_trackID]);
              cursor += [c timelineDuration];
            }
          break;
        }
    }
  /* Redo runs -execute again, and undo reads these long after the
   * autorelease pool that held the array has drained. */
  [_addedIDs release];
  _addedIDs = [ids copy];
  return YES;
}

- (void)undo
{
  if (_mode == VEAddClipsSecondaryTrack)
    {
      for (NSString *cid in _addedIDs)
        [_timeline dropClipWithID:cid];
    }
  else
    {
      /* main-track additions joined the magnetic line, so their removal
       * must close the gap the same way */
      [_timeline removeClipsClosingGap:_addedIDs];
    }
}

@end

#pragma mark - VERemoveClipsCommand

@implementation VERemoveClipsCommand
{
  VETimeline *_timeline;
  NSArray<NSString *> *_requestedIDs;
  NSArray<NSDictionary *> *_removedMain;
  NSArray<NSDictionary *> *_removedSecondary;
  NSDictionary<NSString *, NSNumber *> *_mainStartsBefore;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                         clipIDs:(NSArray<NSString *> *)clipIDs
{
  self = [super initWithName:_(@"Remove Clips")];
  if (self != nil)
    {
      _timeline = timeline;
      NSMutableSet *seen = [NSMutableSet set];
      NSMutableArray *unique = [NSMutableArray array];
      for (NSString *cid in clipIDs ?: @[])
        {
          if ([seen containsObject:cid])
            continue;
          [seen addObject:cid];
          [unique addObject:cid];
        }
      _requestedIDs = [unique copy];
    }
  return self;
}

- (void)dealloc
{
  [_requestedIDs release];
  [_removedMain release];
  [_removedSecondary release];
  [_mainStartsBefore release];
  [super dealloc];
}

- (BOOL)isValid
{
  if (_timeline == nil || [_requestedIDs count] == 0)
    return NO;
  for (NSString *cid in _requestedIDs)
    {
      if ([_timeline clipWithID:cid] == nil)
        return NO;
    }
  return YES;
}

/* Every main-track position is snapshotted, not only the removed ones:
 * scattered multi-selections shift survivors by different amounts, and
 * exact restoration then beats trying to re-derive those shifts. */
- (BOOL)execute
{
  if ([self isValid] == NO)
    return NO;

  NSMutableArray *mainEntries = [NSMutableArray array];
  NSMutableArray *secondaryEntries = [NSMutableArray array];
  NSMutableDictionary<NSString *, NSNumber *> *starts =
    [NSMutableDictionary dictionary];

  for (VEClip *c in _timeline.mainTrack.clips)
    starts[c.uniqueID] = @(c.timelineStart);

  NSMutableArray *mainIDs = [NSMutableArray array];
  NSMutableArray *secondaryIDs = [NSMutableArray array];

  for (NSString *cid in _requestedIDs)
    {
      VEClip *c = [_timeline clipWithID:cid];
      VETrack *track = TrackOfClip(_timeline, c);
      NSDictionary *entry =
        @{ @"clip": [[c copy] autorelease],
           @"trackID": track.uniqueID,
           @"start": @(c.timelineStart) };
      if (track.kind == VETrackKindMain)
        {
          [mainEntries addObject:entry];
          [mainIDs addObject:cid];
        }
      else
        {
          [secondaryEntries addObject:entry];
          [secondaryIDs addObject:cid];
        }
    }

  [_timeline removeClipsClosingGap:mainIDs];
  for (NSString *cid in secondaryIDs)
    [_timeline dropClipWithID:cid];

  [_removedMain release];
  _removedMain = [mainEntries copy];
  [_removedSecondary release];
  _removedSecondary = [secondaryEntries copy];
  [_mainStartsBefore release];
  _mainStartsBefore = [starts copy];
  return YES;
}

- (void)undo
{
  for (NSDictionary *e in _removedSecondary)
    {
      VEClip *c = e[@"clip"];
      PlaceClip(c, [e[@"start"] doubleValue],
                [_timeline trackWithID:e[@"trackID"]]);
    }

  /* The main line is rebuilt rather than patched: stable sorted
   * insertion would land restored clips behind survivors sitting at the
   * same boundary, and pure position assignment cannot repair the stored
   * order afterwards. */
  NSMutableArray<VEClip *> *combined =
    [NSMutableArray arrayWithArray:_timeline.mainTrack.clips];
  for (NSDictionary *e in _removedMain)
    [combined addObject:e[@"clip"]];

  for (VEClip *c in combined)
    {
      NSNumber *s = _mainStartsBefore[c.uniqueID];
      if (s != nil)
        c.timelineStart = s.doubleValue;
    }

  [combined sortUsingComparator:^NSComparisonResult(VEClip *a,
                                                    VEClip *b) {
    if (a.timelineStart < b.timelineStart)
      return NSOrderedAscending;
    if (a.timelineStart > b.timelineStart)
      return NSOrderedDescending;
    return NSOrderedSame;
  }];

  [_timeline.mainTrack removeAllClips];
  for (VEClip *c in combined)
    [_timeline.mainTrack addClip:c];
  [_timeline packMainTrack];
}

@end

#pragma mark - VEMoveClipCommand

@implementation VEMoveClipCommand
{
  VETimeline *_timeline;
  NSString *_clipID;
  NSString *_destTrackID;
  double _newStart;
  BOOL _fromWasMain;
  NSString *_fromTrackID;
  double _fromStart;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                    toTrackKind:(VETrackKind)destKind
                          atTime:(double)newStart
{
  return [self initWithTimeline:timeline
                         clipID:clipID
                  toTrackWithID:[timeline trackForKind:destKind].uniqueID
                         atTime:newStart];
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                   toTrackWithID:(NSString *)trackID
                          atTime:(double)newStart
{
  self = [super initWithName:_(@"Move Clip")];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clipID copy];
      _destTrackID = [trackID copy];
      _newStart = newStart;
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_destTrackID release];
  [_fromTrackID release];
  [super dealloc];
}

- (BOOL)isValid
{
  if (_timeline == nil || _clipID == nil)
    return NO;
  if ([_timeline trackWithID:_destTrackID] == nil)
    return NO;
  if (_newStart < 0.0)
    return NO;
  return YES;
}

- (BOOL)execute
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil || [self isValid] == NO)
    return NO;

  VETrack *source = TrackOfClip(_timeline, clip);
  VETrack *dest = [_timeline trackWithID:_destTrackID];
  if (source == nil || dest == nil)
    return NO;

  _fromWasMain = source.kind == VETrackKindMain;
  [_fromTrackID release];
  _fromTrackID = [source.uniqueID copy];
  _fromStart = clip.timelineStart;
  BOOL toMain = dest.kind == VETrackKindMain;

  if (_fromWasMain)
    {
      /* remove+insert keeps the primary line magnetic through the move */
      if ([_timeline removeClipsClosingGap:@[ _clipID ]] == NO)
        return NO;
      if (toMain)
        [_timeline insertClipsIntoMain:@[ clip ] atTime:_newStart];
      else
        PlaceClip(clip, _newStart, dest);
    }
  else
    {
      if (toMain)
        {
          [_timeline dropClipWithID:_clipID];
          [_timeline insertClipsIntoMain:@[ clip ] atTime:_newStart];
        }
      else
        {
          if ([_timeline moveClipWithID:_clipID
                                 toTime:_newStart
                                toTrack:dest] == NO)
            return NO;
        }
    }
  return YES;
}

- (void)undo
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil)
    return;

  VETrack *current = TrackOfClip(_timeline, clip);
  if (current == nil)
    return;

  if (current.kind == VETrackKindMain)
    [_timeline removeClipsClosingGap:@[ _clipID ]];
  else
    [_timeline dropClipWithID:_clipID];

  if (_fromWasMain)
    [_timeline insertClipsIntoMain:@[ clip ] atTime:_fromStart];
  else
    PlaceClip(clip, _fromStart, [_timeline trackWithID:_fromTrackID]);
}

@end

#pragma mark - VETrimClipCommand

@implementation VETrimClipCommand
{
  VETimeline *_timeline;
  NSString *_clipID;
  VETrimEdge _edge;
  double _time;
  double _oldStart;
  double _oldSourceIn;
  double _oldSourceOut;
  double _oldSpeed;
  BOOL _wasOnMain;
  NSDictionary<NSString *, NSNumber *> *_mainStartsBefore;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                            edge:(VETrimEdge)edge
                 toBoundaryTime:(double)time
{
  self = [super initWithName:_(@"Trim Clip")];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clipID copy];
      _edge = edge;
      _time = time;
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_mainStartsBefore release];
  [super dealloc];
}

- (BOOL)checksPassForClip:(VEClip **)outClip
{
  if (_timeline == nil || _clipID == nil)
    return NO;
  if (_edge != VETrimEdgeLeft && _edge != VETrimEdgeRight)
    return NO;
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil)
    return NO;
  if (outClip != nil)
    *outClip = clip;
  return YES;
}

/* Boundary math shared by validation and execution so a refused trim
 * looks identical whether the stack short-circuits or not. */
- (BOOL)geometryAllowsTrimOfClip:(VEClip *)clip
{
  double oldStart = clip.timelineStart;
  double oldEnd = clip.timelineEnd;
  double speed = clip.speed > 0.0 ? clip.speed : 1.0;

  if (_edge == VETrimEdgeLeft)
    {
      if (_time <= oldStart + VEEps || _time >= oldEnd - VEEps)
        return NO;
      double newIn = clip.sourceIn + (_time - oldStart) * speed;
      if (newIn < 0.0)
        return NO;
    }
  else
    {
      /* rejecting an unchanged end keeps no-op drags from polluting
         history; extending past the end is legal on both track kinds */
      if (_time <= oldStart + VEEps
          || (_time > oldEnd - VEEps && _time < oldEnd + VEEps))
        return NO;
      double newOut = clip.sourceIn + (_time - oldStart) * speed;
      if (newOut <= clip.sourceIn + VEEps)
        return NO;
    }
  return YES;
}

- (BOOL)isValid
{
  VEClip *clip = nil;
  if ([self checksPassForClip:&clip] == NO)
    return NO;
  return [self geometryAllowsTrimOfClip:clip];
}

- (BOOL)execute
{
  VEClip *clip = nil;
  if ([self checksPassForClip:&clip] == NO)
    return NO;
  if ([self geometryAllowsTrimOfClip:clip] == NO)
    return NO;

  VETrack *track = TrackOfClip(_timeline, clip);
  if (track == nil)
    return NO;

  double oldStart = clip.timelineStart;
  double oldEnd = clip.timelineEnd;
  double speed = clip.speed > 0.0 ? clip.speed : 1.0;

  _oldStart = oldStart;
  _oldSourceIn = clip.sourceIn;
  _oldSourceOut = clip.sourceOut;
  _oldSpeed = clip.speed;
  _wasOnMain = track.kind == VETrackKindMain;
  if (_wasOnMain)
    {
      /* Every clip's position, not only main's: undo below restores
       * whatever this dictionary holds regardless of which track a clip
       * is on, so the ripple this trim sends through other tracks comes
       * back out the same way. */
      NSMutableDictionary *starts = [NSMutableDictionary dictionary];
      for (VEClip *c in _timeline.allClips)
        starts[c.uniqueID] = @(c.timelineStart);
      [_mainStartsBefore release];
      _mainStartsBefore = [starts copy];
    }

  if (_edge == VETrimEdgeLeft)
    {
      double delta = _time - oldStart;
      clip.sourceIn += delta * speed;
      clip.timelineStart = _time;
      if (_wasOnMain)
        {
          /* the raw trim opened a hole before the clip; closing it means
           * the clip stays glued and everything from it onwards slides
           * left, which is exactly the magnetic ripple trim semantic */
          for (VEClip *c in _timeline.mainTrack.clips)
            {
              if (c.timelineStart >= _time - VEEps)
                c.timelineStart -= delta;
            }
          RippleOtherTracks(_timeline, _time, -delta);
        }
    }
  else
    {
      [clip setTimelineEndTime:_time];
      if (_wasOnMain)
        {
          double delta = _time - oldEnd;
          for (VEClip *c in _timeline.mainTrack.clips)
            {
              if (c.timelineStart >= oldEnd - VEEps)
                c.timelineStart += delta;
            }
          RippleOtherTracks(_timeline, oldEnd, delta);
        }
    }
  /* a shorter clip can hold less of a dissolve overlap */
  if (_wasOnMain)
    [_timeline packMainTrack];
  return YES;
}

- (void)undo
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil)
    return;

  clip.sourceIn = _oldSourceIn;
  clip.sourceOut = _oldSourceOut;
  clip.timelineStart = _oldStart;
  clip.speed = _oldSpeed;

  if (_wasOnMain)
    {
      for (NSString *cid in _mainStartsBefore)
        {
          VEClip *c = [_timeline clipWithID:cid];
          if (c != nil)
            c.timelineStart = [_mainStartsBefore[cid] doubleValue];
        }
    }
  if (_wasOnMain)
    [_timeline packMainTrack];
}

@end

#pragma mark - VESplitClipCommand

@implementation VESplitClipCommand
{
  VETimeline *_timeline;
  NSString *_clipID;
  double _time;
  VEClip *_beforeSnapshot;
  NSString *_rightID;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                          atTime:(double)time
{
  self = [super initWithName:_(@"Split Clip")];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clipID copy];
      _time = time;
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_beforeSnapshot release];
  [_rightID release];
  [super dealloc];
}

- (BOOL)isValid
{
  return _timeline != nil && _clipID != nil && _time >= 0.0
         && [_timeline clipWithID:_clipID] != nil;
}

- (BOOL)execute
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil || [self isValid] == NO)
    return NO;

  [_beforeSnapshot release];
  _beforeSnapshot = [clip copy];
  NSString *rightID = [_timeline splitClipWithID:_clipID atTime:_time];
  if (rightID == nil)
    {
      [_beforeSnapshot release];
      _beforeSnapshot = nil;
      return NO;
    }
  /* the ID belongs to the right clip, which undo frees */
  [_rightID release];
  _rightID = [rightID copy];
  return YES;
}

- (NSString *)rightClipID
{
  return _rightID;
}

- (void)undo
{
  /* The left half made whole again takes the right half's place, so on
   * the main storyline too its gap must stay open for it; closing it
   * moved what follows under the restored clip. */
  if ([_timeline clipWithID:_rightID] != nil)
    [_timeline dropClipWithID:_rightID];
  VEClip *left = [_timeline clipWithID:_clipID];
  if (left != nil && _beforeSnapshot != nil)
    RestoreClipFields(left, _beforeSnapshot);
}

@end

#pragma mark - VEDuplicateClipsCommand

@implementation VEDuplicateClipsCommand
{
  VETimeline *_timeline;
  NSArray<NSString *> *_clipIDs;
  NSArray<NSString *> *_dupIDs;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                         clipIDs:(NSArray<NSString *> *)clipIDs
{
  self = [super initWithName:_(@"Duplicate Clips")];
  if (self != nil)
    {
      _timeline = timeline;
      _clipIDs = [(clipIDs ?: @[]) copy];
    }
  return self;
}

- (void)dealloc
{
  [_clipIDs release];
  [_dupIDs release];
  [super dealloc];
}

- (BOOL)isValid
{
  if (_timeline == nil || [_clipIDs count] == 0)
    return NO;
  for (NSString *cid in _clipIDs)
    {
      if ([_timeline clipWithID:cid] == nil)
        return NO;
    }
  return YES;
}

/* Ascending processing matters: each main insertion ripples later starts
 * right, and reading each original's end live keeps every duplicate
 * glued behind its own original. */
- (BOOL)execute
{
  if ([self isValid] == NO)
    return NO;

  NSMutableArray *origs = [NSMutableArray array];
  for (NSString *cid in _clipIDs)
    [origs addObject:[_timeline clipWithID:cid]];
  [origs sortUsingComparator:^NSComparisonResult(VEClip *a, VEClip *b) {
    if (a.timelineStart < b.timelineStart)
      return NSOrderedAscending;
    if (a.timelineStart > b.timelineStart)
      return NSOrderedDescending;
    return NSOrderedSame;
  }];

  NSMutableArray *dupIDs = [NSMutableArray array];
  for (VEClip *o in origs)
    {
      VEClip *dup = [o copy];
      dup.uniqueID = [[NSUUID UUID] UUIDString];
      VETrack *track = TrackOfClip(_timeline, o);
      if (track.kind == VETrackKindMain)
        [_timeline insertClipsIntoMain:@[ dup ] afterClip:o];
      else
        {
          dup.timelineStart = o.timelineStart + o.timelineDuration;
          [track addClip:dup];
        }
      [dupIDs addObject:dup.uniqueID];
      [dup release];
    }
  [_dupIDs release];
  _dupIDs = [dupIDs copy];
  return YES;
}

- (void)undo
{
  NSMutableArray *mainDups = [NSMutableArray array];
  for (NSString *cid in _dupIDs)
    {
      VEClip *dup = [_timeline clipWithID:cid];
      if (dup == nil)
        continue;
      VETrack *track = TrackOfClip(_timeline, dup);
      if (track.kind == VETrackKindMain)
        [mainDups addObject:cid];
      else
        [_timeline dropClipWithID:cid];
    }
  [_timeline removeClipsClosingGap:mainDups];
}

@end

#pragma mark - scalar property commands

/* Shared machinery for single-double clip properties: capture-once
 * semantics plus coalescing keyed on the target clip. Subclasses define
 * value bounds and where the value lands. */
@interface VEClipScalarCommand ()
{
@protected
  VETimeline *_timeline;
  NSString *_clipID;
  double _value;
  double _oldValue;
  BOOL _hasOld;
  VELengthChange *_lengthChange;
}
- (VEClip *)targetClip;
- (double)currentValueForClip:(VEClip *)clip;
@end

@implementation VEClipScalarCommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                           value:(double)value
                            name:(NSString *)name
{
  self = [super initWithName:name];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clipID copy];
      _value = value;
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_lengthChange release];
  [super dealloc];
}

- (VEClip *)targetClip
{
  return [_timeline clipWithID:_clipID];
}

- (BOOL)acceptsValue:(double)value
{
  return YES;
}

- (BOOL)isValid
{
  return _timeline != nil && _clipID != nil
         && [self acceptsValue:_value]
         && [self targetClip] != nil;
}

- (BOOL)execute
{
  VEClip *clip = [self targetClip];
  if (clip == nil || [self acceptsValue:_value] == NO)
    return NO;
  /* capturing lazily means a merged series always remembers the value
   * from before the first edit of the series */
  if (_hasOld == NO)
    {
      _oldValue = [self currentValueForClip:clip];
      _hasOld = YES;
      if ([self changesDuration])
        _lengthChange = [[VELengthChange alloc] initWithTimeline:_timeline
                                                            clip:clip];
    }
  [self applyValue:_value toClip:clip];
  [_lengthChange moveFollowingClips];
  return YES;
}

- (double)currentValueForClip:(VEClip *)clip
{
  return 0.0;
}

- (void)applyValue:(double)value toClip:(VEClip *)clip
{
}

- (BOOL)changesDuration
{
  return NO;
}

- (void)undo
{
  VEClip *clip = [self targetClip];
  if (clip != nil)
    [self applyValue:_oldValue toClip:clip];
  [_lengthChange restore];
}

- (void)redo
{
  /* must not route through execute: replaying must not recapture */
  VEClip *clip = [self targetClip];
  if (clip != nil)
    [self applyValue:_value toClip:clip];
  [_lengthChange moveFollowingClips];
}

- (BOOL)coalesceWithCommand:(VECommand *)command
{
  if ([command isKindOfClass:[self class]] == NO)
    return NO;
  VEClipScalarCommand *other = (VEClipScalarCommand *)command;
  if ([other->_clipID isEqual:_clipID] == NO)
    return NO;
  _value = other->_value;
  return YES;
}

@end

@implementation VESetVolumeCommand
- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                           value:(double)value
{
  return [super initWithTimeline:timeline clipID:clipID value:value
                            name:_(@"Set Volume")];
}
- (BOOL)acceptsValue:(double)value
{
  return value >= 0.0;
}
- (double)currentValueForClip:(VEClip *)clip
{
  return clip.volume;
}
- (void)applyValue:(double)value toClip:(VEClip *)clip
{
  clip.volume = value;
}
@end

@implementation VESetOpacityCommand
- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                           value:(double)value
{
  return [super initWithTimeline:timeline clipID:clipID value:value
                            name:_(@"Set Opacity")];
}
- (BOOL)acceptsValue:(double)value
{
  return value >= 0.0 && value <= 1.0;
}
- (double)currentValueForClip:(VEClip *)clip
{
  return clip.opacity;
}
- (void)applyValue:(double)value toClip:(VEClip *)clip
{
  clip.opacity = value;
}
@end

@implementation VESetSpeedCommand
- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                           value:(double)value
{
  return [super initWithTimeline:timeline clipID:clipID value:value
                            name:_(@"Set Speed")];
}
- (BOOL)acceptsValue:(double)value
{
  return value > 0.0;
}
- (double)currentValueForClip:(VEClip *)clip
{
  return clip.speed;
}
- (void)applyValue:(double)value toClip:(VEClip *)clip
{
  /* the source range stays put; timelineDuration derives from speed, so
     slow/fast motion changes project length without touching media */
  clip.speed = value;
}

- (BOOL)changesDuration
{
  return YES;
}
@end

#pragma mark - VESetEffectParameterCommand

@implementation VESetEffectParameterCommand
{
  VETimeline *_timeline;
  NSString *_clipID;
  NSUInteger _index;
  NSString *_paramName;
  double _value;
  double _oldValue;
  BOOL _hasOld;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                     effectIndex:(NSUInteger)index
                  parameterNamed:(NSString *)paramName
                           value:(double)value
{
  self = [super initWithName:_(@"Set Effect Parameter")];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clipID copy];
      _index = index;
      _paramName = [paramName copy];
      _value = value;
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_paramName release];
  [super dealloc];
}

- (VEEffect *)targetEffect
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil || _index >= [clip.effects count])
    return nil;
  return clip.effects[_index];
}

- (BOOL)isValid
{
  return _timeline != nil && _clipID != nil && _paramName != nil
         && [self targetEffect] != nil;
}

- (BOOL)execute
{
  VEEffect *effect = [self targetEffect];
  if (effect == nil)
    return NO;
  if (_hasOld == NO)
    {
      _oldValue = [effect valueForParameterNamed:_paramName];
      _hasOld = YES;
    }
  [effect setNumber:_value forParameterNamed:_paramName];
  return YES;
}

- (void)undo
{
  VEEffect *effect = [self targetEffect];
  if (effect != nil)
    [effect setNumber:_oldValue forParameterNamed:_paramName];
}

- (void)redo
{
  VEEffect *effect = [self targetEffect];
  if (effect != nil)
    [effect setNumber:_value forParameterNamed:_paramName];
}

- (BOOL)coalesceWithCommand:(VECommand *)command
{
  if ([command isKindOfClass:[VESetEffectParameterCommand class]] == NO)
    return NO;
  VESetEffectParameterCommand *other =
    (VESetEffectParameterCommand *)command;
  if ([other->_clipID isEqual:_clipID] == NO)
    return NO;
  if (other->_index != _index)
    return NO;
  if ([other->_paramName isEqual:_paramName] == NO)
    return NO;
  _value = other->_value;
  return YES;
}

@end

#pragma mark - transition commands

@implementation VEAddTransitionCommand
{
  VETimeline *_timeline;
  NSString *_clipID;
  VETransitionEdge _edge;
  NSString *_type;
  double _duration;
  VETransitionModel *_previous;
  NSString *_ownerID;
  VETransitionEdge _ownerEdge;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                            edge:(VETransitionEdge)edge
                  transitionType:(NSString *)transitionType
                 durationSeconds:(double)durationSeconds
{
  self = [super initWithName:_(@"Add Transition")];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clipID copy];
      _edge = edge;
      _type = [transitionType copy];
      _duration = durationSeconds;
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_type release];
  [_previous release];
  [_ownerID release];
  [super dealloc];
}

- (BOOL)isValid
{
  if (_timeline == nil || _clipID == nil || _type.length == 0)
    return NO;
  if (_duration < 0.0)
    return NO;
  return [_timeline clipWithID:_clipID] != nil;
}

/* Replacing an occupied slot stores its previous content so undo can
 * bring back either that transition or the clean cut. */
- (BOOL)execute
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil || [self isValid] == NO)
    return NO;

  VETransitionEdge edge = _edge;
  VEClip *owner = TransitionSlotOwner(_timeline, clip, &edge);
  [_ownerID release];
  _ownerID = [owner.uniqueID copy];
  _ownerEdge = edge;

  VETransitionModel *slot = TransitionInSlot(owner, edge);
  [_previous release];
  _previous = slot != nil ? [slot copy] : nil;

  /* A cut is the absence of a transition, not a transition of its own. */
  if ([_type isEqualToString:VETransitionCut])
    SetTransitionInSlot(owner, edge, nil);
  else
    {
      VETransitionModel *fresh =
        [VETransitionModel transitionWithID:_type
                             durationSeconds:_duration];
      SetTransitionInSlot(owner, edge, fresh);
      /* transitionWithID:durationSeconds: hands back an owned object
       * despite its convenience-constructor name */
      [fresh release];
    }
  [_timeline packMainTrack];
  return YES;
}

- (void)undo
{
  VEClip *owner = [_timeline clipWithID:_ownerID];
  if (owner == nil)
    return;
  SetTransitionInSlot(owner, _ownerEdge, _previous);
  [_timeline packMainTrack];
}

@end

@implementation VERemoveTransitionCommand
{
  VETimeline *_timeline;
  NSString *_clipID;
  VETransitionEdge _edge;
  VETransitionModel *_removed;
  NSString *_ownerID;
  VETransitionEdge _ownerEdge;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                            edge:(VETransitionEdge)edge
{
  self = [super initWithName:_(@"Remove Transition")];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clipID copy];
      _edge = edge;
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_removed release];
  [_ownerID release];
  [super dealloc];
}

- (VEClip *)slotOwnerWithEdge:(VETransitionEdge *)edge
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil)
    return nil;
  *edge = _edge;
  return TransitionSlotOwner(_timeline, clip, edge);
}

- (VETransitionModel *)currentSlot
{
  VETransitionEdge edge;
  VEClip *owner = [self slotOwnerWithEdge:&edge];
  return owner != nil ? TransitionInSlot(owner, edge) : nil;
}

- (BOOL)isValid
{
  return _timeline != nil && _clipID != nil
         && [self currentSlot] != nil;
}

- (BOOL)execute
{
  VETransitionEdge edge;
  VEClip *owner = [self slotOwnerWithEdge:&edge];
  VETransitionModel *slot = owner != nil ? TransitionInSlot(owner, edge) : nil;
  if (slot == nil)
    return NO;
  [_removed release];
  _removed = [slot copy];
  [_ownerID release];
  _ownerID = [owner.uniqueID copy];
  _ownerEdge = edge;
  SetTransitionInSlot(owner, edge, nil);
  [_timeline packMainTrack];
  return YES;
}

- (void)undo
{
  VEClip *owner = [_timeline clipWithID:_ownerID];
  if (owner == nil)
    return;
  SetTransitionInSlot(owner, _ownerEdge, _removed);
  [_timeline packMainTrack];
}

@end

#pragma mark - VESetTitleTextCommand

@implementation VESetTitleTextCommand
{
  VETimeline *_timeline;
  NSString *_clipID;
  NSDictionary<NSString *, id> *_merge;
  NSDictionary *_oldPayload;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
               titlePayloadMerge:(NSDictionary<NSString *, id> *)merge
{
  self = [super initWithName:_(@"Set Title Text")];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clipID copy];
      _merge = [merge copy];
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_merge release];
  [_oldPayload release];
  [super dealloc];
}

- (BOOL)isValid
{
  if (_timeline == nil || _clipID == nil || _merge == nil)
    return NO;
  VEClip *clip = [_timeline clipWithID:_clipID];
  return clip != nil && clip.isTitleClip;
}

- (BOOL)execute
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil || clip.isTitleClip == NO)
    return NO;

  [_oldPayload release];
  _oldPayload = [clip.titlePayload copy];
  NSMutableDictionary *merged =
    [[clip.titlePayload mutableCopy] autorelease]
      ?: [NSMutableDictionary dictionary];
  [merged addEntriesFromDictionary:_merge];
  clip.titlePayload = merged;
  return YES;
}

- (void)undo
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip != nil)
    clip.titlePayload = _oldPayload;
}

@end

#pragma mark - VEAddTrackCommand

@implementation VEAddTrackCommand
{
  VETimeline *_timeline;
  VETrackKind _kind;
  VETrackMediaType _mediaType;
  VETrack *_addedTrack;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                             kind:(VETrackKind)kind
                        mediaType:(VETrackMediaType)mediaType
{
  self = [super initWithName:_(@"Add Track")];
  if (self != nil)
    {
      _timeline = timeline;
      _kind = kind;
      _mediaType = mediaType;
    }
  return self;
}

- (void)dealloc
{
  [_addedTrack release];
  [super dealloc];
}

- (BOOL)isValid
{
  return _timeline != nil;
}

/* Redo re-adds the track object from the first run, so commands recorded
 * after it still find that track by its identity. */
- (BOOL)execute
{
  if (_addedTrack == nil)
    _addedTrack = [[_timeline addTrackOfKind:_kind mediaType:_mediaType] retain];
  else
    [_timeline addTrack:_addedTrack];
  return YES;
}

- (void)undo
{
  [_timeline removeTrack:_addedTrack];
}

@end

#pragma mark - VERemoveTrackCommand

@implementation VERemoveTrackCommand
{
  VETimeline *_timeline;
  NSString *_trackID;
  VETrack *_removedTrack;
  NSUInteger _removedIndex;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                         trackID:(NSString *)trackID
{
  self = [super initWithName:_(@"Remove Track")];
  if (self != nil)
    {
      _timeline = timeline;
      _trackID = [trackID copy];
    }
  return self;
}

- (void)dealloc
{
  [_trackID release];
  [_removedTrack release];
  [super dealloc];
}

- (BOOL)isValid
{
  return [_timeline canRemoveTrack:[_timeline trackWithID:_trackID]];
}

- (BOOL)execute
{
  VETrack *track = [_timeline trackWithID:_trackID];
  if ([_timeline canRemoveTrack:track] == NO)
    return NO;
  [_removedTrack release];
  _removedTrack = [track retain];
  _removedIndex = [_timeline.tracks indexOfObjectIdenticalTo:track];
  [_timeline removeTrack:track];
  return YES;
}

- (void)undo
{
  if (_removedTrack != nil)
    [_timeline insertTrack:_removedTrack atIndex:_removedIndex];
}

@end

#pragma mark - VERippleDeleteCommand

@implementation VERippleDeleteCommand
{
  VETimeline *_timeline;
  NSString *_clipID;
  double _deletedDuration;
  double _deletedStart;
  VEClip *_deletedClip;
  NSDictionary<NSString *, NSNumber *> *_startsBefore;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
{
  self = [super initWithName:_(@"Ripple Delete")];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clipID copy];
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_deletedClip release];
  [_startsBefore release];
  [super dealloc];
}

- (BOOL)isValid
{
  if (_timeline == nil || _clipID == nil)
    return NO;
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil)
    return NO;
  VETrack *track = TrackOfClip(_timeline, clip);
  return track != nil && track.kind == VETrackKindMain;
}

- (BOOL)execute
{
  if ([self isValid] == NO)
    return NO;

  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil)
    return NO;

  _deletedDuration = clip.timelineDuration;
  _deletedStart = clip.timelineStart;
  [_deletedClip release];
  _deletedClip = [clip copy];

  /* Every clip's position, not only main's: undo below restores whatever
   * this dictionary holds regardless of which track a clip is on. */
  NSMutableDictionary *starts = [NSMutableDictionary dictionary];
  for (VEClip *c in _timeline.allClips)
    starts[c.uniqueID] = @(c.timelineStart);
  [_startsBefore release];
  _startsBefore = [starts copy];

  NSMutableArray *toMove = [NSMutableArray array];
  for (VEClip *c in _timeline.mainTrack.clips)
    {
      if (c.timelineStart > clip.timelineEnd - VEEps)
        [toMove addObject:c];
    }

  for (VEClip *c in toMove)
    c.timelineStart -= _deletedDuration;

  /* A title or a piece of music can start anywhere inside the deleted
   * clip's own span, not only after its end (the check above, which
   * matches main-track-only content that is always contiguous with it);
   * anything at or after where the deleted clip itself started is
   * carried along by the same amount. */
  RippleOtherTracks(_timeline, _deletedStart, -_deletedDuration);

  [_timeline removeClipsClosingGap:@[ _clipID ]];

  return YES;
}

- (void)undo
{
  VEClip *restored = [_timeline clipWithID:_clipID];
  if (restored != nil)
    {
      [_timeline removeClipsClosingGap:@[ _clipID ]];
    }

  if (_deletedClip != nil)
    {
      _deletedClip.timelineStart = _deletedStart;
      [_timeline.mainTrack addClip:_deletedClip];
    }

  for (NSString *cid in _startsBefore)
    {
      VEClip *c = [_timeline clipWithID:cid];
      if (c != nil)
        c.timelineStart = [_startsBefore[cid] doubleValue];
    }
  [_timeline packMainTrack];
}

@end

@implementation VEAddMarkerCommand
{
  VETimeline *_timeline;
  double _time;
  NSString *_label;
  VETimelineMarker *_marker;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                            time:(double)time
                           label:(NSString *)label
{
  self = [super initWithName:_(@"Add Marker")];
  if (self != nil)
    {
      _timeline = timeline;
      _time = time;
      _label = [label copy];
    }
  return self;
}

- (void)dealloc
{
  [_label release];
  [_marker release];
  [super dealloc];
}

- (NSString *)markerID
{
  return _marker.uniqueID;
}

- (BOOL)isValid
{
  return _timeline != nil && _time >= 0.0;
}

- (BOOL)execute
{
  if (![self isValid])
    return NO;
  if (_marker == nil)
    {
      VETimelineMarker *marker =
        [VETimelineMarker markerWithTime:_time label:_label color:nil];
      _marker = marker;
    }
  [_timeline addMarker:_marker];
  return YES;
}

- (void)undo
{
  [_timeline removeMarkerWithID:_marker.uniqueID];
}

- (void)redo
{
  [self execute];
}

@end

@implementation VERemoveMarkerCommand
{
  VETimeline *_timeline;
  NSString *_markerID;
  VETimelineMarker *_removed;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                        markerID:(NSString *)markerID
{
  self = [super initWithName:_(@"Remove Marker")];
  if (self != nil)
    {
      _timeline = timeline;
      _markerID = [markerID copy];
    }
  return self;
}

- (void)dealloc
{
  [_markerID release];
  [_removed release];
  [super dealloc];
}

- (BOOL)isValid
{
  return _timeline != nil && [_timeline markerWithID:_markerID] != nil;
}

- (BOOL)execute
{
  VETimelineMarker *marker = [_timeline markerWithID:_markerID];
  if (marker == nil)
    return NO;
  /* Kept so that undo restores the marker itself, not a copy with a new
   * identity that the selection would no longer match. */
  [_removed release];
  _removed = [marker retain];
  [_timeline removeMarkerWithID:_markerID];
  return YES;
}

- (void)undo
{
  [_timeline addMarker:_removed];
}

- (void)redo
{
  [self execute];
}

@end

@implementation VERenameMarkerCommand
{
  VETimeline *_timeline;
  NSString *_markerID;
  NSString *_label;
  NSString *_previousLabel;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                        markerID:(NSString *)markerID
                           label:(NSString *)label
{
  self = [super initWithName:_(@"Rename Marker")];
  if (self != nil)
    {
      _timeline = timeline;
      _markerID = [markerID copy];
      _label = [label copy];
    }
  return self;
}

- (void)dealloc
{
  [_markerID release];
  [_label release];
  [_previousLabel release];
  [super dealloc];
}

- (BOOL)isValid
{
  return _timeline != nil && [_timeline markerWithID:_markerID] != nil;
}

- (BOOL)execute
{
  VETimelineMarker *marker = [_timeline markerWithID:_markerID];
  if (marker == nil)
    return NO;
  [_previousLabel release];
  _previousLabel = [marker.label copy];
  marker.label = _label;
  return YES;
}

- (void)undo
{
  [_timeline markerWithID:_markerID].label = _previousLabel;
}

- (void)redo
{
  [self execute];
}

@end

@implementation VEMoveMarkerCommand
{
  VETimeline *_timeline;
  NSString *_markerID;
  double _time;
  double _previousTime;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                        markerID:(NSString *)markerID
                          toTime:(double)time
{
  self = [super initWithName:_(@"Move Marker")];
  if (self != nil)
    {
      _timeline = timeline;
      _markerID = [markerID copy];
      _time = time;
    }
  return self;
}

- (void)dealloc
{
  [_markerID release];
  [super dealloc];
}

- (BOOL)isValid
{
  return _timeline != nil && _time >= 0.0
         && [_timeline markerWithID:_markerID] != nil;
}

- (BOOL)execute
{
  VETimelineMarker *marker = [_timeline markerWithID:_markerID];
  if (marker == nil || _time < 0.0)
    return NO;
  _previousTime = marker.time;
  marker.time = _time;
  return YES;
}

- (void)undo
{
  [_timeline markerWithID:_markerID].time = _previousTime;
}

- (void)redo
{
  [self execute];
}

@end

@implementation VESetClipGeometryCommand
{
  VETimeline *_timeline;
  NSString *_clipID;
  VEClipGeometryParameter _parameter;
  double _value;
  double _previousValue;
  BOOL _hadValue;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                       parameter:(VEClipGeometryParameter)parameter
                           value:(double)value
{
  static NSString * const names[] = { @"Move Clip", @"Move Clip",
                                      @"Scale Clip", @"Rotate Clip" };
  self = [super initWithName:names[parameter]];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clipID copy];
      _parameter = parameter;
      _value = value;
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [super dealloc];
}

- (VEKeyframes *)keyframesOfClip:(VEClip *)clip
{
  switch (_parameter)
    {
      case VEClipGeometryPositionX: return clip.positionXKeyframes;
      case VEClipGeometryPositionY: return clip.positionYKeyframes;
      case VEClipGeometryScale:     return clip.scaleKeyframes;
      case VEClipGeometryRotation:  return clip.rotationKeyframes;
    }
  return nil;
}

- (BOOL)isValid
{
  return _timeline != nil && [_timeline clipWithID:_clipID] != nil;
}

- (BOOL)execute
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil)
    return NO;
  VEKeyframes *keyframes = [self keyframesOfClip:clip];
  /* Only the value at the start belongs to this command; keyframes the
   * user set later stay as they are. */
  _hadValue = [[keyframes keyTimes] containsObject:@0.0];
  _previousValue = _hadValue ? [keyframes valueAtTime:0.0] : 0.0;
  [keyframes setValue:_value atTime:0.0];
  return YES;
}

- (void)undo
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  VEKeyframes *keyframes = [self keyframesOfClip:clip];
  if (_hadValue)
    [keyframes setValue:_previousValue atTime:0.0];
  else
    [keyframes removeValueAtTime:0.0];
}

- (void)redo
{
  [self execute];
}

@end
