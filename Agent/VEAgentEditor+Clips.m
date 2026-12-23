/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor+Operations.h"

#import "VEAddSoundCommand.h"
#import "VEAgentSupport.h"
#import "VEBatchCommand.h"
#import "VEClip+Edits.h"
#import "VEEditingCommands.h"
#import "VEFilmEdits.h"
#import "VEProject+Clips.h"

#include <math.h>

static const double kSame = 1e-6;

/* What a track takes, for an error. */
static NSString *ContentOf(VETrack *track)
{
  switch (track.kind)
    {
      case VETrackKindMain:
      case VETrackKindOverlay:
        return @"pictures";
      case VETrackKindMusic:
        return @"sound";
      case VETrackKindTitles:
        return @"titles";
    }
  return nil;
}

static BOOL Takes(VETrack *track, BOOL sound, BOOL title)
{
  switch (track.kind)
    {
      case VETrackKindMain:
      case VETrackKindOverlay:
        return !sound;
      case VETrackKindMusic:
        return sound;
      case VETrackKindTitles:
        return title;
    }
  return NO;
}

@implementation VEAgentEditor (Clips)

#pragma mark - Adding

/* The clips for the media, with the part of them that was asked for. */
+ (NSArray<VEClip *> *)newClipsForStep:(VEAgentStep *)step
                                 error:(NSError **)error
{
  NSArray<VEMediaAsset *> *assets = [step assets: @"media" error: error];
  if (assets == nil)
    return nil;
  BOOL part = [step has: @"from"] || [step has: @"to"];
  if (part && [assets count] > 1)
    VERefuse(@"\"from\" and \"to\" belong to one medium. Add the others with "
             @"operations of their own.");
  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (VEMediaAsset *asset in assets)
    {
      VEClip *clip = [step.project clipOfAsset: asset];
      BOOL still = [step.project isStill: clip];
      if (asset.mediaType != VEMediaTypeImage && asset.durationSeconds <= 0.0)
        VERefuse(@"The length of the medium \"%@\" is not known, so no clip "
                 @"can be made of it.", asset.uniqueID);
      if (still && part)
        VERefuse(@"A photo has no \"from\" and \"to\"; say with \"seconds\" "
                 @"how long it is shown.");
      if (!still && [step has: @"seconds"])
        VERefuse(@"\"seconds\" is for photos. Of a video or a sound choose a "
                 @"part with \"from\" and \"to\".");
      if ([step has: @"seconds"])
        clip.sourceOut = [step number: @"seconds"];
      if (part)
        {
          double from = [step number: @"from"];
          double to = [step has: @"to"] ? [step number: @"to"]
                                        : asset.durationSeconds;
          if (to > asset.durationSeconds + kSame)
            VERefuse(@"The medium lasts %@, so \"to\" cannot be %@.",
                     VESeconds(asset.durationSeconds), VESeconds(to));
          if (to - from < VEShortestClip - kSame)
            VERefuse(@"From %@ to %@ is less than the 0.1 s that a clip "
                     @"needs.", VESeconds(from), VESeconds(to));
          clip.sourceIn = from;
          clip.sourceOut = to;
        }
      [clips addObject: clip];
    }
  return clips;
}

+ (VECommand *)addForStep:(VEAgentStep *)step error:(NSError **)error
{
  VEProject *project = step.project;
  VETimeline *timeline = step.timeline;
  NSArray<VEClip *> *clips = [self newClipsForStep: step error: error];
  if (clips == nil)
    return nil;
  BOOL sound = ![project hasPicture: clips[0]];
  for (VEClip *clip in clips)
    if ([project hasPicture: clip] == sound)
      VERefuse(@"Pictures and sounds go on different tracks. Add them with "
               @"two operations.");
  VETrack *track = nil;
  if ([step has: @"track"])
    {
      track = [step track: @"track" error: error];
      if (track == nil)
        return nil;
      if (!Takes(track, sound, NO))
        VERefuse(@"%@ takes %@. %@", [timeline nameForTrack: track],
                 ContentOf(track), sound
                   ? @"Sound goes on a music track such as A1."
                   : @"Pictures go on V1, the storyline, or on V2 and above.");
    }
  else if (!sound)
    track = timeline.mainTrack;

  BOOL storyline = track == timeline.mainTrack;
  if (!storyline && ![step has: @"at"])
    VERefuse(@"\"at\" is missing: when the clip begins on this track. Only "
             @"on the storyline it can go to the end by itself.");
  double end = [timeline.mainTrack lastClipEnd];
  double at = [step has: @"at"] ? [step number: @"at"] : end;
  if (storyline && at > end + kSame)
    VERefuse(@"The storyline ends at %@ and has no gaps, so nothing can be "
             @"added to it at %@.", VESeconds(end), VESeconds(at));

  NSUInteger count = [clips count];
  step.clipsMade = [clips valueForKey: @"uniqueID"];
  step.afterwards = ^BOOL(NSError **problem) {
    VEClip *first = [timeline clipWithID: step.clipsMade[0]];
    step.text = [NSString stringWithFormat: @"Adds %@ to %@ at %@.",
      VECount(count, sound ? @"sound" : @"clip"),
      [timeline nameForTrack: [timeline trackContainingClipID: first.uniqueID]],
      VESeconds(first.timelineStart)];
    NSMutableArray *added = [NSMutableArray array];
    for (NSString *clipID in step.clipsMade)
      [added addObject: [timeline clipWithID: clipID]];
    return storyline || [step checkRoomOfClips: added error: problem];
  };
  if (track == nil)
    return [[[VEAddSoundCommand alloc] initWithTimeline: timeline clips: clips
      preferredTrackID: nil atTime: at name: _(@"Add Clips")] autorelease];
  if (!storyline)
    return [[[VEAddClipsCommand alloc] initWithTimeline: timeline clips: clips
      onTrackWithID: track.uniqueID atTime: at] autorelease];
  if (at >= end - kSame)
    return [[[VEAddClipsCommand alloc] initWithTimeline: timeline
                                                  clips: clips] autorelease];
  return [VEFilmEdits commandToInsertClips: clips atTime: at
    inProject: project name: _(@"Add Clips") error: error];
}

#pragma mark - Moving

/* The place on the storyline, counted without the clips that move. */
+ (NSUInteger)placeForStep:(VEAgentStep *)step
                     clips:(NSArray<VEClip *> *)moved error:(NSError **)error
{
  NSMutableArray<VEClip *> *others =
    [NSMutableArray arrayWithArray: step.timeline.mainTrack.clips];
  [others removeObjectsInArray: moved];
  int ways = 0;
  for (NSString *way in @[ @"before", @"after", @"position" ])
    ways += [step has: way] ? 1 : 0;
  if (ways != 1 || [step has: @"at"])
    {
      *error = VEAgentError(VEAgentErrorOperation, @"On the storyline clips "
        @"follow each other without gaps. Say where with one of \"before\", "
        @"\"after\" and \"position\", and not with \"at\".");
      return NSNotFound;
    }
  if ([step has: @"position"])
    {
      NSInteger position = [step integer: @"position"];
      if (position > (NSInteger)[others count] + 1)
        {
          *error = VEAgentError(VEAgentErrorOperation, @"\"position\" can be "
            @"from 1 to %lu here, not %ld.",
            (unsigned long)[others count] + 1, (long)position);
          return NSNotFound;
        }
      return (NSUInteger)position - 1;
    }
  NSString *way = [step has: @"before"] ? @"before" : @"after";
  VEClip *beside = [step clip: way error: error];
  if (beside == nil)
    return NSNotFound;
  NSUInteger index = [others indexOfObjectIdenticalTo: beside];
  if (index == NSNotFound)
    {
      *error = VEAgentError(VEAgentErrorOperation, @"\"%@\" has to be a clip "
        @"of the storyline that does not move itself.", way);
      return NSNotFound;
    }
  return [way isEqualToString: @"before"] ? index : index + 1;
}

+ (VECommand *)moveForStep:(VEAgentStep *)step error:(NSError **)error
{
  VETimeline *timeline = step.timeline;
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil)
    return nil;
  VEClip *first = clips[0];
  VETrack *source = [timeline trackContainingClipID: first.uniqueID];
  VETrack *target = source;
  if ([step has: @"track"])
    {
      target = [step track: @"track" error: error];
      if (target == nil)
        return nil;
    }
  VETrack *main = timeline.mainTrack;
  for (VEClip *clip in clips)
    {
      VETrack *own = [timeline trackContainingClipID: clip.uniqueID];
      if ((own == main) != (source == main))
        VERefuse(@"Clips of the storyline and of other tracks cannot be moved "
                 @"together. Use two operations.");
      if ([clips count] > 1 && (source == main) != (target == main))
        VERefuse(@"To or from the storyline clips are moved one by one.");
      if ([clips count] > 1 && target != main && [step has: @"track"]
          && target != own)
        VERefuse(@"Several clips stay on their own tracks. Move them to "
                 @"another track one by one.");
      VETrack *there = [step has: @"track"] ? target : own;
      if (!Takes(there, ![step.project hasPicture: clip], clip.isTitleClip))
        VERefuse(@"%@ takes %@, and %@ is something else.",
                 [timeline nameForTrack: there], ContentOf(there),
                 [step placeOfClip: clip]);
    }

  NSUInteger place = NSNotFound;
  double at = 0.0;
  if (target == main)
    {
      place = [self placeForStep: step clips: clips error: error];
      if (place == NSNotFound)
        return nil;
    }
  else
    {
      for (NSString *way in @[ @"before", @"after", @"position" ])
        if ([step has: way])
          VERefuse(@"\"%@\" is for the storyline. On %@ say with \"at\" when "
                   @"the clip begins.", way, [timeline nameForTrack: target]);
      if (![step has: @"at"])
        VERefuse(@"\"at\" is missing: when the clip begins on %@.",
                 [timeline nameForTrack: target]);
      at = [step number: @"at"];
      for (VEClip *clip in clips)
        if (clip.timelineStart + at - first.timelineStart < -kSame)
          VERefuse(@"%@ would begin before the film does.",
                   [step placeOfClip: clip]);
    }

  NSString *what = [step placeOfClips: clips];
  VEMoveClipCommand *move = [[[VEMoveClipCommand alloc]
    initWithTimeline: timeline clipID: first.uniqueID
       toTrackWithID: target.uniqueID atTime: at] autorelease];
  move.companionIDs = [clips valueForKey: @"uniqueID"];
  move.storylineIndex = place;
  step.afterwards = ^BOOL(NSError **problem) {
    step.text = [NSString stringWithFormat: @"Moves %@ to %@ on %@.", what,
      VESeconds(first.timelineStart), [timeline nameForTrack: target]];
    return [step checkRoomOfClips: clips error: problem];
  };
  return move;
}

+ (VECommand *)orderForStep:(VEAgentStep *)step error:(NSError **)error
{
  VETimeline *timeline = step.timeline;
  NSArray<VEClip *> *order = [step clips: @"clips" error: error];
  if (order == nil)
    return nil;
  NSArray<VEClip *> *now = timeline.mainTrack.clips;
  if (![[NSSet setWithArray: order] isEqual: [NSSet setWithArray: now]])
    VERefuse(@"\"clips\" has to name each clip of the storyline once. It has "
             @"%lu and the list %lu.", (unsigned long)[now count],
             (unsigned long)[order count]);
  NSMutableArray<VECommandBuilder> *steps = [NSMutableArray array];
  for (NSUInteger i = 0; i < [order count]; i++)
    if (order[i] != now[i])
      {
        NSString *clipID = order[i].uniqueID;
        [steps addObject: [[^VECommand *(NSError **problem) {
          (void)problem;
          VEMoveClipCommand *move = [[[VEMoveClipCommand alloc]
            initWithTimeline: timeline clipID: clipID
               toTrackWithID: timeline.mainTrack.uniqueID atTime: 0.0]
            autorelease];
          move.storylineIndex = i;
          return move;
        } copy] autorelease]];
      }
  if ([steps count] == 0)
    VERefuse(@"The clips of the storyline are in this order already.");
  step.text = [NSString stringWithFormat:
    @"Puts the %lu clips of the storyline into another order.",
    (unsigned long)[order count]];
  return [[[VEBatchCommand alloc] initWithName: _(@"Move Clip")
                                      builders: steps] autorelease];
}

#pragma mark - Trimming

/* The part of the media that the clip has afterwards. */
+ (BOOL)from:(double *)from to:(double *)to forStep:(VEAgentStep *)step
        clip:(VEClip *)clip error:(NSError **)error
{
  double rate = clip.isFrozen ? 1.0 : clip.speed;
  BOOL still = [step.project isStill: clip];
  *from = clip.sourceIn;
  *to = clip.sourceOut;
  if (![step has: @"from"] && ![step has: @"to"] && ![step has: @"length"])
    VERefuse(@"Say what the clip keeps: \"from\" and \"to\" in seconds of its "
             @"media, or its \"length\" in the film.");
  if (still && ([step has: @"from"] || [step has: @"to"]))
    VERefuse(@"%@ is a title, a photo or a held picture and has no \"from\" "
             @"and \"to\"; say its \"length\".", [step placeOfClip: clip]);
  if ([step has: @"to"] && [step has: @"length"])
    VERefuse(@"\"to\" and \"length\" say the same thing. Give one of them.");
  if ([step has: @"from"])
    *from = [step number: @"from"];
  if ([step has: @"to"])
    *to = [step number: @"to"];
  if ([step has: @"length"])
    {
      double length = [step number: @"length"] * rate;
      /* Played backwards a clip begins with the end of its media. */
      if (clip.isReversed && !clip.isFrozen && ![step has: @"from"])
        *from = *to - length;
      else
        *to = *from + length;
    }
  if ((*to - *from) / rate < VEShortestClip - kSame)
    VERefuse(@"The clip would last %@, and 0.1 s is the shortest.",
             VESeconds((*to - *from) / rate));
  double media = [step.project mediaLengthOfClip: clip];
  if (!still && (*from < -kSame || *to > media + kSame))
    VERefuse(@"The media of the clip lasts %@, so it can show 0 s to %@ of it "
             @"and not %@ to %@. At its speed %@ is the longest it can last "
             @"with this start.", VESeconds(media), VESeconds(media),
             VESeconds(*from), VESeconds(*to),
             VESeconds((clip.isReversed ? *to : media - *from) / rate));
  if (still && (*to - *from) / rate > VELongestStill + kSame)
    VERefuse(@"A still can last from 0.1 s to 3600 s.");
  return YES;
}

+ (VECommand *)trimForStep:(VEAgentStep *)step error:(NSError **)error
{
  VETimeline *timeline = step.timeline;
  VEClip *clip = [step clip: @"clip" error: error];
  double from = 0.0, to = 0.0;
  if (clip == nil
      || ![self from: &from to: &to forStep: step clip: clip error: error])
    return nil;
  BOOL backwards = clip.isReversed && !clip.isFrozen;
  double begins = backwards ? to : from;
  double ends = backwards ? from : to;
  if (fabs(from - clip.sourceIn) < kSame && fabs(to - clip.sourceOut) < kSame)
    VERefuse(@"The clip is trimmed like this already.");
  if ([timeline trackContainingClipID: clip.uniqueID] != timeline.mainTrack
      && [clip boundaryForSourceTime: begins] < -kSame)
    VERefuse(@"The clip would begin before the film does. Move it to a later "
             @"time first.");

  VECommandBuilder (^edge)(VETrimEdge, double) =
    ^VECommandBuilder(VETrimEdge which, double source) {
      return [[^VECommand *(NSError **problem) {
        (void)problem;
        return [[[VETrimClipCommand alloc] initWithTimeline: timeline
          clipID: clip.uniqueID edge: which
          toBoundaryTime: [clip boundaryForSourceTime: source]] autorelease];
      } copy] autorelease];
    };
  NSMutableArray<VECommandBuilder> *steps = [NSMutableArray array];
  double oldBegins = backwards ? clip.sourceOut : clip.sourceIn;
  double oldEnds = backwards ? clip.sourceIn : clip.sourceOut;
  if (fabs(ends - oldEnds) >= kSame)
    [steps addObject: edge(VETrimEdgeRight, ends)];
  /* The clip must not become nothing in between. */
  if (fabs(begins - oldBegins) >= kSame)
    [steps insertObject: edge(VETrimEdgeLeft, begins) atIndex:
      [clip boundaryForSourceTime: ends] <= clip.timelineStart + kSame
        ? 0 : [steps count]];
  NSString *what = [step placeOfClip: clip];
  double before = clip.timelineDuration;
  step.afterwards = ^BOOL(NSError **problem) {
    step.text = [NSString stringWithFormat: @"Trims %@ from %@ to %@.", what,
      VESeconds(before), VESeconds(clip.timelineDuration)];
    return [step checkRoomOfClips: @[ clip ] error: problem];
  };
  return [[[VEBatchCommand alloc] initWithName: _(@"Trim Clip")
                                      builders: steps] autorelease];
}

#pragma mark - Splitting and deleting

+ (VECommand *)splitForStep:(VEAgentStep *)step error:(NSError **)error
{
  VEClip *clip = [step clip: @"clip" error: error];
  if (clip == nil)
    return nil;
  double at = [step number: @"at"];
  if (at <= clip.timelineStart + VEShortestClip + kSame
      || at >= clip.timelineEnd - VEShortestClip - kSame)
    VERefuse(@"%@ ends at %@. It can be split where more than 0.1 s stays on "
             @"both sides, and not at %@.", [step placeOfClip: clip],
             VESeconds(clip.timelineEnd), VESeconds(at));
  step.text = [NSString stringWithFormat: @"Splits %@ at %@.",
                        [step placeOfClip: clip], VESeconds(at)];
  VESplitClipCommand *split = [[[VESplitClipCommand alloc]
    initWithTimeline: step.timeline clipID: clip.uniqueID atTime: at]
    autorelease];
  step.afterwards = ^BOOL(NSError **problem) {
    (void)problem;
    step.clipsMade = [step clipsSinceThen];
    step.rightPart = step.clipsMade[0];
    return YES;
  };
  return split;
}

+ (VECommand *)deleteForStep:(VEAgentStep *)step error:(NSError **)error
{
  VETimeline *timeline = step.timeline;
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil)
    return nil;
  VETrack *main = timeline.mainTrack;
  BOOL close = [step flag: @"closeGap"];
  NSMutableArray<VEClip *> *others = [NSMutableArray array];
  for (VEClip *clip in clips)
    if ([timeline trackContainingClipID: clip.uniqueID] != main)
      [others addObject: clip];
    else if ([step has: @"closeGap"] && !close)
      VERefuse(@"%@ is on the storyline, which has no gaps. Leave "
               @"\"closeGap\" out, or put something else in its place.",
               [step placeOfClip: clip]);

  step.text = [NSString stringWithFormat: @"Deletes %@%@.",
    [step placeOfClips: clips], close && [others count] > 0
      ? @" and closes the gap on its track" : @""];
  NSMutableArray<VECommandBuilder> *steps = [NSMutableArray array];
  if (close)
    {
      /* From the end, so that the times before stay what they are. */
      [others sortUsingComparator: ^NSComparisonResult(VEClip *a, VEClip *b) {
        return a.timelineStart > b.timelineStart ? NSOrderedAscending
          : NSOrderedDescending;
      }];
      for (VEClip *gap in others)
        {
          VETrack *track = [timeline trackContainingClipID: gap.uniqueID];
          NSMutableArray<NSString *> *later = [NSMutableArray array];
          VEClip *next = nil;
          for (VEClip *clip in track.clips)
            if (clip.timelineStart >= gap.timelineEnd - kSame
                && ![clips containsObject: clip])
              {
                next = next ?: clip;
                [later addObject: clip.uniqueID];
              }
          if (next == nil)
            continue;
          double length = gap.timelineDuration;
          [steps addObject: [[^VECommand *(NSError **problem) {
            (void)problem;
            VEMoveClipCommand *move = [[[VEMoveClipCommand alloc]
              initWithTimeline: timeline clipID: next.uniqueID
                 toTrackWithID: track.uniqueID
                        atTime: next.timelineStart - length] autorelease];
            move.companionIDs = later;
            return move;
          } copy] autorelease]];
        }
    }
  NSArray<NSString *> *clipIDs = [clips valueForKey: @"uniqueID"];
  [steps addObject: [[^VECommand *(NSError **problem) {
    (void)problem;
    return [[[VERemoveClipsCommand alloc] initWithTimeline: timeline
                                                   clipIDs: clipIDs]
             autorelease];
  } copy] autorelease]];
  return [[[VEBatchCommand alloc] initWithName: _(@"Remove Clips")
                                      builders: steps] autorelease];
}

+ (VECommand *)duplicateForStep:(VEAgentStep *)step error:(NSError **)error
{
  VETimeline *timeline = step.timeline;
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil)
    return nil;
  step.text = [NSString stringWithFormat: @"Duplicates %@.",
                        [step placeOfClips: clips]];
  step.afterwards = ^BOOL(NSError **problem) {
    step.clipsMade = [step clipsSinceThen];
    NSMutableArray *copies = [NSMutableArray array];
    for (NSString *clipID in step.clipsMade)
      [copies addObject: [timeline clipWithID: clipID]];
    return [step checkRoomOfClips: copies error: problem];
  };
  return [[[VEDuplicateClipsCommand alloc] initWithTimeline: timeline
    clipIDs: [clips valueForKey: @"uniqueID"]] autorelease];
}

#pragma mark - The table

+ (NSArray<VEAgentOperation *> *)clipOperations
{
  VEAgentParameter *(^one)(void) = ^{
    return [VEParameter(@"clip", VEAgentClip, @"The clip.") needed];
  };
  VEAgentParameter *(^several)(void) = ^{
    return [VEParameter(@"clips", VEAgentClips, @"The clips.") needed];
  };
  return @[
    VEMakingOperation(@"addClips", @"Puts media from the library into the "
      @"film, one after the other: pictures into the storyline, sounds on a "
      @"free music track, or on a track that is named. At a time inside of a "
      @"clip of the storyline that clip is cut in two.", @[
        [VEParameter(@"media", VEAgentAssets,
                     @"The ids of the media in the library.") needed],
        VEParameter(@"at", VEAgentMoment, @"When the first one begins; the end "
                    @"of the storyline when left out."),
        VEParameter(@"track", VEAgentTrack,
                    @"The track, such as \"V2\" for a picture in front."),
        [[VEParameter(@"from", VEAgentNumber, @"Where the clip begins in its "
                      @"media.") from: 0.0 to: 1e6 unit: @"seconds"]
          otherwise: @0],
        [VEParameter(@"to", VEAgentNumber, @"Where the clip ends in its "
                     @"media; its end when left out.")
          from: 0.0 to: 1e6 unit: @"seconds"],
        [VEParameter(@"seconds", VEAgentNumber, @"How long a photo is shown; "
                     @"what the project says when left out.")
          from: VEShortestClip to: VELongestStill unit: @"seconds"] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self addForStep: step error: error];
      }),
    VEOperation(@"moveClips", @"Moves clips: on the storyline to another "
      @"place between the others, on other tracks to another time, or one "
      @"clip to another track.", @[
        several(),
        VEParameter(@"track", VEAgentTrack,
                    @"The track to move to; its own when left out."),
        VEParameter(@"at", VEAgentMoment, @"When the first of the clips begins, "
                    @"on any track but the storyline."),
        VEParameter(@"before", VEAgentClip,
                    @"The clip of the storyline to go before."),
        VEParameter(@"after", VEAgentClip,
                    @"The clip of the storyline to go behind."),
        [VEParameter(@"position", VEAgentInteger, @"The place on the "
                     @"storyline, 1 for the first, counted without the clips "
                     @"that move.") from: 1 to: 1e6 unit: nil] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self moveForStep: step error: error];
      }),
    VEOperation(@"orderStoryline", @"Puts all clips of the storyline into "
      @"another order.", @[
        [VEParameter(@"clips", VEAgentClips,
                     @"Every clip of the storyline, in the new order.")
          needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self orderForStep: step error: error];
      }),
    VEOperation(@"trimClip", @"Sets which part of its media a clip shows, or "
      @"how long it lasts. On the storyline the clips behind it follow.", @[
        one(),
        [VEParameter(@"from", VEAgentNumber, @"The first moment of the media "
                     @"that is shown.") from: 0.0 to: 1e6 unit: @"seconds"],
        [VEParameter(@"to", VEAgentNumber, @"The last moment of the media "
                     @"that is shown.") from: 0.0 to: 1e6 unit: @"seconds"],
        [VEParameter(@"length", VEAgentNumber, @"How long the clip lasts in "
                     @"the film.")
          from: VEShortestClip to: 1e6 unit: @"seconds"] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self trimForStep: step error: error];
      }),
    VEMakingOperation(@"splitClip", @"Cuts a clip in two. With \"as\": "
      @"\"a\", or when the clip was called \"$a\", the part behind the cut is "
      @"\"$a.right\".", @[
        one(),
        [VEParameter(@"at", VEAgentMoment, @"When to cut.") needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self splitForStep: step error: error];
      }),
    VEOperation(@"deleteClips", @"Takes clips out of the film; their media "
      @"stay in the library. The storyline closes up, and the titles and "
      @"sounds of later clips move along with them.", @[
        several(),
        VEParameter(@"closeGap", VEAgentFlag, @"Whether later clips on the "
                    @"same track close the gap. The storyline always does; "
                    @"other tracks only when this is true.") ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self deleteForStep: step error: error];
      }),
    VEMakingOperation(@"duplicateClips", @"Puts a copy of each clip right "
      @"behind it.", @[ several() ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self duplicateForStep: step error: error];
      }) ];
}

@end
