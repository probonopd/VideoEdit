/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEEditingCommands.h"
#import "VECaptionTies.h"
#import "VETrack.h"
#import "VEClip+Keystrokes.h"
#import "VETransitionModel.h"
#import "VEKeyframes.h"
#import "VETimelineMarker.h"

/* Tolerance shared by all boundary math so float dust from ripple shifts
 * cannot flip a validation verdict. */
static const double VEEps = 1e-9;
/* Times that came from a file or a text field. */
static const double kSameTime = 1e-6;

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

NSString * const VEClipsGaveWayNotification = @"VEClipsGaveWayNotification";

@implementation VEClipRoom
{
  VETimeline *_timeline;
  /* By ID: undoing a removal puts copies of the clips back. */
  NSArray<NSString *> *_storyline;
  NSDictionary<NSString *, NSArray<NSNumber *> *> *_places;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
{
  self = [super init];
  if (self != nil)
    {
      _timeline = timeline;
      _storyline = [[timeline.mainTrack.clips valueForKey: @"uniqueID"] copy];
      NSMutableDictionary *places = [NSMutableDictionary dictionary];
      for (VETrack *track in timeline.tracks)
        if (track.kind != VETrackKindMain)
          for (VEClip *clip in track.clips)
            places[clip.uniqueID] = @[ @(clip.timelineStart),
                                       @(clip.timelineEnd) ];
      _places = [places copy];
    }
  return self;
}

- (void)dealloc
{
  [_storyline release];
  [_places release];
  [super dealloc];
}

/* The pictures that are still there follow each other as before. */
- (BOOL)storylineKeptItsOrder
{
  NSArray *now = [_timeline.mainTrack.clips valueForKey: @"uniqueID"];
  NSMutableArray *still = [NSMutableArray array];
  NSMutableArray *known = [NSMutableArray array];
  NSSet *present = [NSSet setWithArray: now];
  NSSet *old = [NSSet setWithArray: _storyline];
  for (NSString *clipID in _storyline)
    if ([present containsObject: clipID])
      [still addObject: clipID];
  for (NSString *clipID in now)
    if ([old containsObject: clipID])
      [known addObject: clipID];
  return [still isEqual: known];
}

- (void)makeRoomExceptForClips:(NSArray<VEClip *> *)moved
{
  BOOL kept = [self storylineKeptItsOrder];
  NSMutableDictionary *gaveWay = [NSMutableDictionary dictionary];
  for (VETrack *track in _timeline.tracks)
    {
      if (track.kind == VETrackKindMain)
        continue;
      NSMutableArray<VEClip *> *clips = [NSMutableArray array];
      /* Captions go with a moment of the picture, not with their start. */
      for (VEClip *clip in track.clips)
        if (_places[clip.uniqueID] != nil && ![moved containsObject: clip]
            && ![clip isKeystrokeCaption])
          [clips addObject: clip];
      [clips sortUsingComparator: ^NSComparisonResult(VEClip *a, VEClip *b) {
        NSComparisonResult now =
          [@(a.timelineStart) compare: @(b.timelineStart)];
        NSComparisonResult before = [_places[a.uniqueID][0]
                                      compare: _places[b.uniqueID][0]];
        if (kept)
          return before != NSOrderedSame ? before : now;
        return now != NSOrderedSame ? now : before;
      }];
      [self makeRoomForClips: clips gaveWay: gaveWay];
    }
  if ([gaveWay count] > 0)
    [[NSNotificationCenter defaultCenter]
      postNotificationName: VEClipsGaveWayNotification
                    object: _timeline
                  userInfo: gaveWay];
}

- (void)makeRoomForClips:(NSArray<VEClip *> *)clips
                 gaveWay:(NSMutableDictionary *)gaveWay
{
  NSUInteger count = [clips count];
  if (count < 2)
    return;
  double *begin = malloc(count * sizeof(double));
  double *end = malloc(count * sizeof(double));
  double *newEnd = malloc(count * sizeof(double));
  double *later = malloc(count * sizeof(double));
  if (begin == NULL || end == NULL || newEnd == NULL || later == NULL)
    [NSException raise: NSMallocException format: @"No memory for %lu clips",
                 (unsigned long)count];
  for (NSUInteger i = 0; i < count; i++)
    {
      VEClip *clip = clips[i];
      NSArray<NSNumber *> *place = _places[clip.uniqueID];
      begin[i] = [place[0] doubleValue];
      end[i] = [place[1] doubleValue];
      double start = clip.timelineStart;
      double needed = start;
      for (NSUInteger j = 0; j < i; j++)
        {
          BOOL wereApart = end[j] <= begin[i] + kSameTime
            || end[i] <= begin[j] + kSameTime;
          if (wereApart)
            needed = MAX(needed, newEnd[j]);
          else
            needed = MAX(needed, start + later[j]);
        }
      later[i] = needed > start + kSameTime ? needed - start : 0.0;
      if (later[i] > 0.0)
        {
          clip.timelineStart = needed;
          gaveWay[clip.uniqueID] = @(later[i]);
        }
      newEnd[i] = clip.timelineEnd;
    }
  free(begin);
  free(end);
  free(newEnd);
  free(later);
}

@end

/* Titles, music and overlays belong to the picture they were placed over.
 * This remembers which storyline clip each of them starts with, before the
 * storyline changes, and puts them back there afterwards. */
@interface VEPictureTies : NSObject
- (instancetype)initWithTimeline:(VETimeline *)timeline;
/* The clips in moved were taken somewhere else by hand. */
- (void)followStorylineWithMovedClips:(NSArray<VEClip *> *)moved;
@end

@implementation VEPictureTies
{
  VETimeline *_timeline;
  NSArray<VEClip *> *_storyline;
  NSMapTable *_oldStarts;
  NSMapTable *_oldEnds;
  VEClipRoom *_room;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
{
  self = [super init];
  if (self != nil)
    {
      _timeline = timeline;
      _storyline = [timeline.mainTrack.clips copy];
      _room = [[VEClipRoom alloc] initWithTimeline:timeline];
      _oldStarts = [[NSMapTable strongToStrongObjectsMapTable] retain];
      _oldEnds = [[NSMapTable strongToStrongObjectsMapTable] retain];
      for (VEClip *clip in [timeline allClips])
        {
          [_oldStarts setObject:@(clip.timelineStart) forKey:clip];
          [_oldEnds setObject:@(clip.timelineEnd) forKey:clip];
        }
    }
  return self;
}

- (void)dealloc
{
  [_storyline release];
  [_oldStarts release];
  [_oldEnds release];
  [_room release];
  [super dealloc];
}

/* The picture that was showing, or the last one before that time. */
- (NSUInteger)indexOfPictureAtTime:(double)time
{
  NSUInteger found = 0;
  for (NSUInteger i = 0; i < [_storyline count]; i++)
    if ([[_oldStarts objectForKey:_storyline[i]] doubleValue] <= time + VEEps)
      found = i;
  return found;
}

- (void)followStorylineWithMovedClips:(NSArray<VEClip *> *)moved
{
  if ([_storyline count] == 0)
    return;
  VETrack *main = _timeline.mainTrack;
  NSArray<VEClip *> *now = main.clips;
  for (VETrack *track in _timeline.tracks)
    {
      if (track == main)
        continue;
      for (VEClip *clip in track.clips)
        {
          NSNumber *oldStart = [_oldStarts objectForKey:clip];
          if (oldStart == nil || [moved containsObject:clip])
            continue;
          double start = [oldStart doubleValue];
          NSUInteger index = [self indexOfPictureAtTime:start];
          VEClip *picture = _storyline[index];
          double pictureStart = [[_oldStarts objectForKey:picture] doubleValue];
          double pictureEnd = [[_oldEnds objectForKey:picture] doubleValue];

          /* Music under several pictures goes with none that is taken
           * elsewhere, and what begins with the film goes on doing so. */
          BOOL under =
            [[_oldEnds objectForKey:clip] doubleValue] > pictureEnd + VEEps;
          if (under && (start < VEEps || [moved containsObject:picture]))
            continue;

          if ([now containsObject:picture])
            {
              clip.timelineStart =
                picture.timelineStart + (start - pictureStart);
              continue;
            }
          /* Its picture is gone: it starts where the next one does now. */
          double cut = main.lastClipEnd;
          for (NSUInteger i = index + 1; i < [_storyline count]; i++)
            if ([now containsObject:_storyline[i]])
              {
                cut = _storyline[i].timelineStart;
                break;
              }
          clip.timelineStart = cut + MAX(0.0, start - pictureEnd);
        }
    }
  [_room makeRoomExceptForClips:moved];
}

@end

@implementation VELengthChange
{
  VETimeline *_timeline;
  /* By ID: undoing a removal puts copies of the clips back. */
  NSString *_clipID;
  NSString *_nextID;
  double _oldLength;
  double _oldFollowingStart;
  NSDictionary<NSString *, NSNumber *> *_starts;
  BOOL _hasMovedClips;
  VECaptionTies *_captionTies;
  VEClipRoom *_room;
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
      _captionTies = [[VECaptionTies alloc] initWithTimeline:timeline];
      _room = [[VEClipRoom alloc] initWithTimeline:timeline];
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_nextID release];
  [_starts release];
  [_captionTies release];
  [_room release];
  [super dealloc];
}

- (void)moveFollowingClips
{
  [self moveClipsAfterChange];
  [_captionTies follow];
}

- (BOOL)hasMovedClips
{
  return _hasMovedClips;
}

- (void)moveClipsAfterChange
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil || fabs([clip timelineDuration] - _oldLength) < VEEps)
    return;
  _hasMovedClips = YES;

  VETrack *track = TrackOfClip(_timeline, clip);
  VEClip *next = [_timeline clipWithID:_nextID];
  if (track.kind == VETrackKindMain)
    {
      [_timeline packMainTrack];
      double start = next != nil ? next.timelineStart : clip.timelineEnd;
      RippleOtherTracks(_timeline, _oldFollowingStart,
                        start - _oldFollowingStart);
      [_room makeRoomExceptForClips:nil];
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
  [_captionTies restore];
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
      /* Not before its turn: it can depend on what the others did. */
      if (![command isValid] || ![command execute])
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

/* A slider dragged for several clips sends the same group again and again:
 * each part merges with its counterpart, or none does. */
- (BOOL)canCoalesceWithCommand:(VECommand *)command
{
  if (![command isKindOfClass: [VEGroupCommand class]])
    return NO;
  VEGroupCommand *other = (VEGroupCommand *)command;
  NSUInteger count = [_commands count];
  if ([other->_commands count] != count
      || ![other.name isEqualToString: self.name])
    return NO;
  for (NSUInteger i = 0; i < count; i++)
    if (![_commands[i] canCoalesceWithCommand: other->_commands[i]])
      return NO;
  return YES;
}

- (BOOL)coalesceWithCommand:(VECommand *)command
{
  if (![self canCoalesceWithCommand: command])
    return NO;
  VEGroupCommand *other = (VEGroupCommand *)command;
  for (NSUInteger i = 0; i < [_commands count]; i++)
    [_commands[i] coalesceWithCommand: other->_commands[i]];
  return YES;
}

- (BOOL)repeatsAfterMerge
{
  for (VECommand *command in _commands)
    if ([command repeatsAfterMerge])
      return YES;
  return NO;
}

@end

@implementation VEAddClipsCommand
{
  NSArray<VEClip *> *_templates;
  VEAddClipsMode _mode;
  double _time;
  NSString *_trackID;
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
        name = _(@"Add Clips");
        break;
      case VEAddClipsInsertIntoMain:
        name = _(@"Insert Clips");
        break;
      case VEAddClipsSecondaryTrack:
        name = _(@"Add Overlay Clip");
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

- (BOOL)perform
{
  if ([self isValid] == NO)
    return NO;

  NSArray<VEClip *> *toAdd = DeepCopyClips(_templates);
  VEPictureTies *ties =
    [[[VEPictureTies alloc] initWithTimeline:_timeline] autorelease];
  switch (_mode)
    {
      case VEAddClipsAppendToMain:
        [_timeline appendClipsToMain:toAdd];
        break;
      case VEAddClipsInsertIntoMain:
        [_timeline insertClipsIntoMain:toAdd atTime:_time];
        [ties followStorylineWithMovedClips:nil];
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
  return YES;
}

@end

#pragma mark - VERemoveClipsCommand

@implementation VERemoveClipsCommand
{
  NSArray<NSString *> *_requestedIDs;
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

- (BOOL)perform
{
  VEPictureTies *ties =
    [[[VEPictureTies alloc] initWithTimeline:_timeline] autorelease];
  NSMutableArray *mainIDs = [NSMutableArray array];
  for (NSString *cid in _requestedIDs)
    {
      VEClip *clip = [_timeline clipWithID:cid];
      if (TrackOfClip(_timeline, clip).kind == VETrackKindMain)
        [mainIDs addObject:cid];
      else
        [_timeline dropClipWithID:cid];
    }
  [_timeline removeClipsClosingGap:mainIDs];
  [ties followStorylineWithMovedClips:nil];
  return YES;
}

@end

#pragma mark - VEMoveClipCommand

@implementation VEMoveClipCommand
{
  NSString *_clipID;
  NSString *_destTrackID;
  double _newStart;
  NSArray<NSString *> *_companionIDs;
  NSUInteger _storylineIndex;
}

@synthesize companionIDs = _companionIDs;
@synthesize storylineIndex = _storylineIndex;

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
      _storylineIndex = NSNotFound;
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_destTrackID release];
  [_companionIDs release];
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
  if (_storylineIndex != NSNotFound
      && (_storylineIndex > [_timeline.mainTrack.clips count]
          || [_timeline trackWithID:_destTrackID] != _timeline.mainTrack))
    return NO;
  return YES;
}

- (BOOL)perform
{
  VEClip *clip = [[[_timeline clipWithID:_clipID] retain] autorelease];
  VETrack *source = TrackOfClip(_timeline, clip);
  VETrack *dest = [_timeline trackWithID:_destTrackID];
  if (source == nil || dest == nil)
    return NO;

  VETrack *main = _timeline.mainTrack;
  VEPictureTies *ties =
    [[[VEPictureTies alloc] initWithTimeline:_timeline] autorelease];
  NSMutableArray<VEClip *> *moved = [NSMutableArray arrayWithObject:clip];
  if (source == main && dest == main)
    {
      /* Together, in the order in which they are shown. */
      [moved removeAllObjects];
      for (VEClip *c in main.clips)
        if (c == clip || [_companionIDs containsObject:c.uniqueID])
          [moved addObject:c];
      /* To the nearest cut: moved by less than half of its neighbour a
       * clip stays where it is. */
      NSUInteger index = [_timeline storylineIndexForClips:moved
                                                    heldBy:clip
                                                    atTime:_newStart];
      if (_storylineIndex != NSNotFound)
        index = MIN(_storylineIndex, [main.clips count] - [moved count]);
      NSMutableArray *ids = [NSMutableArray array];
      for (VEClip *c in moved)
        [ids addObject:c.uniqueID];
      [_timeline removeClipsClosingGap:ids];
      [_timeline insertClipsIntoMain:moved atIndex:index];
    }
  else if (dest == main)
    {
      NSUInteger index = [_timeline storylineIndexNearestTime:_newStart
                                                 withoutClips:nil];
      if (_storylineIndex != NSNotFound)
        index = _storylineIndex;
      [_timeline dropClipWithID:_clipID];
      [_timeline insertClipsIntoMain:moved atIndex:index];
    }
  else if (source == main)
    {
      [_timeline removeClipsClosingGap:@[ _clipID ]];
      PlaceClip(clip, _newStart, dest);
    }
  else
    {
      double by = _newStart - clip.timelineStart;
      for (NSString *cid in _companionIDs)
        {
          VEClip *c = [_timeline clipWithID:cid];
          if (c != nil && c != clip && TrackOfClip(_timeline, c) != main)
            [moved addObject:c];
        }
      /* Together as far as the first of them can go. */
      for (VEClip *c in moved)
        by = MAX(by, -c.timelineStart);
      for (VEClip *c in moved)
        {
          VETrack *track = c == clip ? dest : TrackOfClip(_timeline, c);
          double start = c.timelineStart + by;
          [_timeline dropClipWithID:c.uniqueID];
          PlaceClip(c, start, track);
        }
      return YES;
    }
  [ties followStorylineWithMovedClips:moved];
  return YES;
}

@end

#pragma mark - VETrimClipCommand

@implementation VETrimClipCommand
{
  NSString *_clipID;
  VETrimEdge _edge;
  double _time;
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
  double media = [_timeline mediaLengthOfClip:clip];

  if (_edge == VETrimEdgeLeft)
    {
      /* Earlier than now brings back what was trimmed off, as far as the
       * media goes; a free clip cannot begin before the film does. */
      if (fabs(_time - oldStart) < VEEps || _time >= oldEnd - VEEps)
        return NO;
      if (_time < 0.0
          && TrackOfClip(_timeline, clip).kind != VETrackKindMain)
        return NO;
      if (!clip.isFrozen && !clip.isReversed && !clip.isTitleClip
          && clip.sourceIn + (_time - oldStart) * speed < -VEEps)
        return NO;
      if (clip.isReversed && media > 0.0 && _time < oldStart
          && _time < [clip earliestStartWithMediaLength:media] - kSameTime)
        return NO;
    }
  else
    {
      /* rejecting an unchanged end keeps no-op drags from polluting
         history; extending past the end is legal on both track kinds, as
         far as the media goes */
      if (_time <= oldStart + VEEps
          || (_time > oldEnd - VEEps && _time < oldEnd + VEEps))
        return NO;
      if (clip.isReversed && !clip.isFrozen
          && clip.sourceOut - (_time - oldStart) * speed < -VEEps)
        return NO;
      if (_time > oldEnd
          && _time > [clip latestEndWithMediaLength:media] + kSameTime)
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

- (BOOL)perform
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  VETrack *track = TrackOfClip(_timeline, clip);
  double oldStart = clip.timelineStart;
  double oldEnd = clip.timelineEnd;
  VEClipRoom *room =
    [[[VEClipRoom alloc] initWithTimeline:_timeline] autorelease];

  if (_edge == VETrimEdgeLeft)
    [clip setTimelineStartTime:_time];
  else
    [clip setTimelineEndTime:_time];
  if (track.kind != VETrackKindMain)
    return YES;

  /* On the storyline the clip stays where it began and what follows
   * closes up or makes room, on the other tracks too. */
  clip.timelineStart = oldStart;
  [_timeline packMainTrack];
  if (_edge == VETrimEdgeLeft)
    RippleOtherTracks(_timeline, MAX(_time, oldStart), oldStart - _time);
  else
    RippleOtherTracks(_timeline, oldEnd, _time - oldEnd);
  [room makeRoomExceptForClips:nil];
  return YES;
}

@end

#pragma mark - VESplitClipCommand

@implementation VESplitClipCommand
{
  NSString *_clipID;
  double _time;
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
  [_rightID release];
  [super dealloc];
}

- (BOOL)isValid
{
  return _timeline != nil && _clipID != nil && _time >= 0.0
         && [_timeline clipWithID:_clipID] != nil;
}

- (BOOL)perform
{
  NSString *rightID = [_timeline splitClipWithID:_clipID atTime:_time];
  if (rightID == nil)
    return NO;
  [_rightID release];
  _rightID = [rightID copy];
  return YES;
}

- (NSString *)rightClipID
{
  return _rightID;
}

@end

#pragma mark - VEDuplicateClipsCommand

@implementation VEDuplicateClipsCommand
{
  NSArray<NSString *> *_clipIDs;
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
- (BOOL)perform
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

  VEPictureTies *ties =
    [[[VEPictureTies alloc] initWithTimeline:_timeline] autorelease];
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
      [dup release];
    }
  [ties followStorylineWithMovedClips:nil];
  return YES;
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
  BOOL _movesClips;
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
  _movesClips = [_lengthChange hasMovedClips];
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
  if (clip == nil)
    return;
  /* A part of a group meets what the parts before it make of the film,
   * which a merge has changed. */
  if ([self changesDuration])
    {
      [_lengthChange release];
      _lengthChange = [[VELengthChange alloc] initWithTimeline:_timeline
                                                          clip:clip];
    }
  [self applyValue:_value toClip:clip];
  [_lengthChange moveFollowingClips];
}

- (BOOL)repeatsAfterMerge
{
  return _movesClips;
}

- (BOOL)canCoalesceWithCommand:(VECommand *)command
{
  if ([command isKindOfClass:[self class]] == NO)
    return NO;
  VEClipScalarCommand *other = (VEClipScalarCommand *)command;
  if ([other->_clipID isEqual:_clipID] == NO)
    return NO;
  return YES;
}

- (BOOL)coalesceWithCommand:(VECommand *)command
{
  if (![self canCoalesceWithCommand: command])
    return NO;
  VEClipScalarCommand *other = (VEClipScalarCommand *)command;
  _value = other->_value;
  _movesClips = _movesClips || other->_movesClips;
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

- (BOOL)canCoalesceWithCommand:(VECommand *)command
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
  return YES;
}

- (BOOL)coalesceWithCommand:(VECommand *)command
{
  if (![self canCoalesceWithCommand: command])
    return NO;
  VESetEffectParameterCommand *other = (VESetEffectParameterCommand *)command;
  _value = other->_value;
  return YES;
}

@end

#pragma mark - transition commands

@implementation VEAddTransitionCommand
{
  NSString *_clipID;
  VETransitionEdge _edge;
  NSString *_type;
  double _duration;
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

- (BOOL)perform
{
  VEClip *clip = [_timeline clipWithID:_clipID];
  if (clip == nil || [self isValid] == NO)
    return NO;

  VETransitionEdge edge = _edge;
  VEClip *owner = TransitionSlotOwner(_timeline, clip, &edge);
  [_ownerID release];
  _ownerID = [owner.uniqueID copy];
  _ownerEdge = edge;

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

/* A slider dragged for the length of a transition is one step. */
- (BOOL)canCoalesceWithCommand:(VECommand *)command
{
  if (![command isKindOfClass: [VEAddTransitionCommand class]])
    return NO;
  VEAddTransitionCommand *other = (VEAddTransitionCommand *)command;
  if (![other->_ownerID isEqualToString: _ownerID]
      || other->_ownerEdge != _ownerEdge
      || ![other->_type isEqualToString: _type])
    return NO;
  return YES;
}

- (BOOL)coalesceWithCommand:(VECommand *)command
{
  if (![self canCoalesceWithCommand: command])
    return NO;
  VEAddTransitionCommand *other = (VEAddTransitionCommand *)command;
  _duration = other->_duration;
  [self adoptOutcomeOfCommand: other];
  return YES;
}

@end

@implementation VERemoveTransitionCommand
{
  NSString *_clipID;
  VETransitionEdge _edge;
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

- (BOOL)perform
{
  VETransitionEdge edge;
  VEClip *owner = [self slotOwnerWithEdge:&edge];
  SetTransitionInSlot(owner, edge, nil);
  [_timeline packMainTrack];
  return YES;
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
  NSString *_clipID;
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

- (BOOL)perform
{
  VEPictureTies *ties =
    [[[VEPictureTies alloc] initWithTimeline:_timeline] autorelease];
  [_timeline removeClipsClosingGap:@[ _clipID ]];
  [ties followStorylineWithMovedClips:nil];
  return YES;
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
  NSString *names[] = { _(@"Move Clip"), _(@"Move Clip"),
                        _(@"Scale Clip"), _(@"Rotate Clip") };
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
