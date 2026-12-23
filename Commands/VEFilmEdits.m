/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEFilmEdits.h"

#import "VEBatchCommand.h"
#import "VEClip+Edits.h"
#import "VEClip+Zoom.h"
#import "VEClipStateCommand.h"
#import "VEEditingCommands.h"
#import "VEEffectCatalog.h"
#import "VEHideAreaCommand.h"
#import "VEProject+Clips.h"
#import "VERemoveRangeCommand.h"
#import "VEShortenWaitingCommand.h"

#include <math.h>

/* A clip is not cut nearer to one of its ends than this. */
static const double kSmallestPiece = 0.1;
static const double kSame = 1e-6;

static NSError *Problem(NSString *format, ...)
{
  va_list ap;
  va_start(ap, format);
  NSString *text = [[[NSString alloc] initWithFormat: format
                                           arguments: ap] autorelease];
  va_end(ap);
  return [NSError errorWithDomain: VEBatchErrorDomain code: 2
                         userInfo: @{ NSLocalizedDescriptionKey: text }];
}

@implementation VEFilmEdits

+ (VECommand *)commandToChangeClips:(NSArray<VEClip *> *)clips
                          inProject:(VEProject *)project
                               name:(NSString *)name
                           mutation:(void (^)(VEClip *clip))mutation
{
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  for (VEClip *clip in clips)
    [parts addObject: [[[VEClipStateCommand alloc]
      initWithTimeline: project.timeline clipID: clip.uniqueID name: name
              mutation: mutation] autorelease]];
  if ([parts count] == 1)
    return parts[0];
  return [[[VEGroupCommand alloc] initWithName: name commands: parts]
           autorelease];
}

/* Two devices do not begin at the same moment, see -soundsRecordedWithClip:. */
static BOOL LiesWithin(VEClip *sound, VEClip *clip)
{
  return sound.timelineStart > clip.timelineStart - 0.1 - kSame
    && sound.timelineEnd < clip.timelineEnd + 0.1 + kSame;
}

+ (NSArray<VEClip *> *)soundsOfClips:(NSArray<VEClip *> *)clips
                       thatPlayAlong:(BOOL)along
                           inProject:(VEProject *)project
{
  NSMutableArray<VEClip *> *sounds = [NSMutableArray array];
  for (VEClip *clip in clips)
    for (VEClip *sound in [project soundsRecordedWithClip: clip])
      if (LiesWithin(sound, clip) == along
          && [clips indexOfObjectIdenticalTo: sound] == NSNotFound
          && [sounds indexOfObjectIdenticalTo: sound] == NSNotFound)
        [sounds addObject: sound];
  return sounds;
}

+ (VECommand *)commandToPlayClips:(NSArray<VEClip *> *)clips
                          atSpeed:(double)speed
                       keepsPitch:(NSNumber *)keepsPitch
                        inProject:(VEProject *)project
                             name:(NSString *)name
{
  NSMutableArray<VEClip *> *all = [NSMutableArray array];
  for (VEClip *clip in clips)
    {
      NSMutableArray<VEClip *> *sounds = [NSMutableArray arrayWithArray:
        [self soundsOfClips: @[ clip ] thatPlayAlong: YES inProject: project]];
      [sounds removeObjectsInArray: clips];
      [sounds removeObjectsInArray: all];
      /* What gets shorter goes first and what gets longer last, so that no
       * other sound is in the way in between. */
      if (speed > clip.speed)
        {
          [all addObjectsFromArray: sounds];
          [all addObject: clip];
        }
      else
        {
          [all addObject: clip];
          [all addObjectsFromArray: sounds];
        }
    }
  return [self commandToChangeClips: all inProject: project name: name
                           mutation: ^(VEClip *clip) {
    [clip playAtSpeed: speed keepsPitch: keepsPitch];
  }];
}

/* The only clip of the storyline that plays at a time, not counting its
 * ends. In a transition there are two and it is none. */
+ (VEClip *)clipOpenAtTime:(double)time inProject:(VEProject *)project
{
  VEClip *found = nil;
  for (VEClip *clip in project.timeline.mainTrack.clips)
    if (time > clip.timelineStart + kSame && time < clip.timelineEnd - kSame)
      {
        if (found != nil)
          return nil;
        found = clip;
      }
  return found;
}

/* A step for each: cut a clip in two, unless there is none, and put others
 * in at that time. */
+ (VECommand *)commandToSplit:(VEClip *)open
                  insertClips:(NSArray<VEClip *> *)clips
                       atTime:(double)time
                    inProject:(VEProject *)project
                         name:(NSString *)name
{
  VETimeline *timeline = project.timeline;
  NSMutableArray<VECommandBuilder> *steps = [NSMutableArray array];
  NSString *openID = [[open.uniqueID copy] autorelease];
  if (open != nil)
    [steps addObject: [[^VECommand *(NSError **error) {
      (void)error;
      return [[[VESplitClipCommand alloc] initWithTimeline: timeline
        clipID: openID atTime: time] autorelease];
    } copy] autorelease]];
  [steps addObject: [[^VECommand *(NSError **error) {
    (void)error;
    return [[[VEAddClipsCommand alloc] initWithTimeline: timeline
      clips: clips insertAtTime: time] autorelease];
  } copy] autorelease]];
  return [[[VEBatchCommand alloc] initWithName: name builders: steps]
           autorelease];
}

+ (BOOL)canCut:(VEClip *)clip atTime:(double)time error:(NSError **)error
{
  if (time > clip.timelineStart + kSmallestPiece + kSame
      && time < clip.timelineEnd - kSmallestPiece - kSame)
    return YES;
  *error = Problem(_(@"%.2f s is nearer than 0.1 s to an end of the clip "
                     @"from %.2f s to %.2f s. Use that end instead."),
                   time, clip.timelineStart, clip.timelineEnd);
  return NO;
}

+ (VECommand *)commandToInsertClips:(NSArray<VEClip *> *)clips
                             atTime:(double)time
                          inProject:(VEProject *)project
                               name:(NSString *)name
                              error:(NSError **)error
{
  VEClip *open = [self clipOpenAtTime: time inProject: project];
  if (open != nil && ![self canCut: open atTime: time error: error])
    return nil;
  return [self commandToSplit: open insertClips: clips atTime: time
                    inProject: project name: name];
}

+ (VECommand *)commandToFreezeAtTime:(double)time
                             seconds:(double)seconds
                           inProject:(VEProject *)project
                               still:(VEClip **)still
                               error:(NSError **)error
{
  VEClip *shown = nil;
  for (VEClip *clip in project.timeline.mainTrack.clips)
    if (shown == nil && time >= clip.timelineStart - kSame
        && time < clip.timelineEnd - kSame)
      shown = clip;
  if (shown == nil || shown.isTitleClip)
    {
      *error = shown == nil
        ? Problem(_(@"The storyline shows nothing at %.2f s."), time)
        : Problem(_(@"The storyline shows a title at %.2f s, which is still "
                    @"already."), time);
      return nil;
    }
  *still = [shown freezeFrameClipAtTimelineTime: time duration: seconds];
  return [self commandToInsertClips: @[ *still ] atTime: time
                          inProject: project name: _(@"Add Freeze Frame")
                              error: error];
}

#pragma mark - Transitions

+ (double)longestTransition:(NSString *)transitionID
                     atEdge:(VETransitionEdge)edge
                     ofClip:(VEClip *)clip
                  inProject:(VEProject *)project
{
  VETransitionModel *transition =
    [[VETransitionModel transitionWithID: transitionID
                         durationSeconds: 1.0] autorelease];
  NSArray<VEClip *> *clips = project.timeline.mainTrack.clips;
  NSUInteger index = [clips indexOfObjectIdenticalTo: clip];
  VEClip *other = nil;
  if (index != NSNotFound && edge == VETransitionEdgeIn && index > 0)
    other = clips[index - 1];
  if (index != NSNotFound && edge == VETransitionEdgeOut
      && index + 1 < [clips count])
    other = clips[index + 1];
  double shortest = clip.timelineDuration;
  if (other != nil && [transition overlapsClips])
    shortest = MIN(shortest, other.timelineDuration);
  return shortest / 2.0;
}

+ (VECommand *)commandToAddTransition:(NSString *)transitionID
                              seconds:(double)seconds
                          borderWidth:(double)width
                          borderColor:(NSString *)colorHex
                               toEdge:(VETransitionEdge)edge
                               ofClip:(VEClip *)clip
                            inProject:(VEProject *)project
{
  VETimeline *timeline = project.timeline;
  VECommand *add = [[[VEAddTransitionCommand alloc]
    initWithTimeline: timeline clipID: clip.uniqueID edge: edge
      transitionType: transitionID durationSeconds: seconds] autorelease];
  if (width < 0.0
      || ![VETransitionModel isMoveTransitionID: transitionID])
    return add;
  /* Between two clips it belongs to the one before. */
  VEClip *owner = clip;
  VETransitionEdge place = edge;
  if (edge == VETransitionEdgeIn && [timeline clipBefore: clip] != nil)
    {
      owner = [timeline clipBefore: clip];
      place = VETransitionEdgeOut;
    }
  VECommand *border = [[[VEClipStateCommand alloc]
    initWithTimeline: timeline clipID: owner.uniqueID
                name: _(@"Add Transition") mutation: ^(VEClip *changed) {
    VETransitionModel *added = place == VETransitionEdgeIn
      ? changed.transitionIn : changed.transitionOut;
    added.borderWidth = width;
    added.borderColorHex = colorHex;
  }] autorelease];
  return [[[VEGroupCommand alloc] initWithName: _(@"Add Transition")
                                      commands: @[ add, border ]] autorelease];
}

#pragma mark - Waiting and pauses

+ (NSArray<NSArray<NSNumber *> *> *)
    ranges:(NSArray<NSArray<NSNumber *> *> *)ranges
    leavingAtStart:(double)start atEnd:(double)end
{
  NSMutableArray *left = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in ranges)
    {
      double from = [range[0] doubleValue] + start;
      double to = [range[1] doubleValue] - end;
      if (to > from + kSame)
        [left addObject: @[ @(from), @(to) ]];
    }
  return left;
}

+ (BOOL)checkRanges:(NSArray<NSArray<NSNumber *> *> *)ranges
             ofClip:(VEClip *)clip error:(NSError **)error
{
  /* What stays between two cuts has to be a clip of its own. */
  double free = clip.timelineStart;
  NSMutableArray<NSNumber *> *places = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in ranges)
    [places addObjectsFromArray: range];
  [places addObject: @(clip.timelineEnd)];
  for (NSUInteger i = 0; i < [places count]; i++)
    {
      double place = [places[i] doubleValue];
      double piece = place - free;
      BOOL touches = fabs(piece) <= kSame && i % 2 == 0;
      if (!touches && piece < kSmallestPiece + kSame)
        {
          *error = i + 1 == [places count] || piece < -kSame
              || (i == 0 && piece < 0.0)
            ? Problem(_(@"The clip lasts from %.2f s to %.2f s. A range has "
                        @"to lie in it, and to end with it or 0.1 s before."),
                      clip.timelineStart, clip.timelineEnd)
            : Problem(_(@"From %.2f s to %.2f s is less than the 0.1 s that "
                        @"a piece of a clip needs. Leave the range out, or "
                        @"join it with the one beside it."), free, place);
          return NO;
        }
      free = place;
    }
  return YES;
}

/* The sound on both sides of a cut that has just been made. */
+ (VECommand *)commandToFade:(double)fade aroundCutAt:(double)time
                   inProject:(VEProject *)project
{
  NSMutableArray<VEClip *> *touched = [NSMutableArray array];
  for (VETrack *track in project.timeline.tracks)
    for (VEClip *left in track.clips)
      for (VEClip *right in track.clips)
        if (left != right && [project hasSound: left]
            && [left.assetID isEqualToString: right.assetID]
            && fabs(left.timelineEnd - time) < kSame
            && fabs(right.timelineStart - time) < kSame)
          [touched addObjectsFromArray: @[ left, right ]];
  return [self commandToChangeClips: touched inProject: project
                               name: _(@"Cut Pauses")
                           mutation: ^(VEClip *clip) {
    double most = MIN(fade, clip.timelineDuration / 2.0);
    if (fabs(clip.timelineEnd - time) < kSame)
      clip.fadeOutSeconds = MAX(clip.fadeOutSeconds, most);
    if (fabs(clip.timelineStart - time) < kSame)
      clip.fadeInSeconds = MAX(clip.fadeInSeconds, most);
  }];
}

+ (VECommand *)commandToCutRanges:(NSArray<NSArray<NSNumber *> *> *)ranges
                          ofSound:(VEClip *)clip
                        soundFade:(double)fade
                        inProject:(VEProject *)project
                            error:(NSError **)error
{
  if (![self checkRanges: ranges ofClip: clip error: error])
    return nil;
  NSMutableArray<VECommandBuilder> *steps = [NSMutableArray array];
  /* From the end, so that the times of the others stay right. */
  for (NSArray<NSNumber *> *range in [ranges reverseObjectEnumerator])
    {
      double from = [range[0] doubleValue], to = [range[1] doubleValue];
      [steps addObject: [[^VECommand *(NSError **problem) {
        (void)problem;
        return [[[VERemoveRangeCommand alloc] initWithProject: project
          from: from to: to closesGap: YES] autorelease];
      } copy] autorelease]];
      if (fade > 0.0)
        [steps addObject: [[^VECommand *(NSError **problem) {
          (void)problem;
          return [self commandToFade: fade aroundCutAt: from
                           inProject: project];
        } copy] autorelease]];
    }
  return [[[VEBatchCommand alloc] initWithName: _(@"Cut Pauses")
                                      builders: steps] autorelease];
}

+ (VECommand *)commandToShortenRanges:(NSArray<NSArray<NSNumber *> *> *)ranges
                               ofClip:(VEClip *)clip
                                speed:(double)speed
                            soundFade:(double)fade
                            inProject:(VEProject *)project
                                error:(NSError **)error
{
  VETimeline *timeline = project.timeline;
  if ([timeline trackContainingClipID: clip.uniqueID] != timeline.mainTrack)
    {
      *error = Problem(_(@"Only a clip of the storyline can be shortened "
                         @"inside."));
      return nil;
    }
  if (![self checkRanges: ranges ofClip: clip error: error])
    return nil;
  if (speed > 0.0 && clip.speed * speed > VEFastestSpeed + kSame)
    {
      *error = Problem(_(@"The clip plays at %gx already, and %gx is the "
                         @"fastest a clip can play."), clip.speed,
                       VEFastestSpeed);
      return nil;
    }
  NSMutableArray<NSString *> *sounds = [NSMutableArray array];
  for (VEClip *sound in [project soundsRecordedWithClip: clip])
    [sounds addObject: sound.uniqueID];
  VEShortenWaitingCommand *command = [[[VEShortenWaitingCommand alloc]
    initWithTimeline: timeline clipID: clip.uniqueID soundIDs: sounds
              ranges: ranges speed: speed] autorelease];
  command.soundFade = fade;
  return command;
}

#pragma mark - Hiding

+ (VECommand *)commandToHideArea:(NSRect)area
                          ofClip:(VEClip *)clip
                            from:(double)from
                              to:(double)to
                       inProject:(VEProject *)project
                           error:(NSError **)error
{
  if (from < clip.timelineStart - kSame || to > clip.timelineEnd + kSame
      || to <= from)
    {
      *error = Problem(_(@"The clip lasts from %.2f s to %.2f s, and the "
                         @"times have to lie in it."), clip.timelineStart,
                       clip.timelineEnd);
      return nil;
    }
  NSSize picture = [project pictureSizeOfClip: clip];
  VEProjectSettings *film = project.settings;
  NSRect part = picture.width <= 0.0 || picture.height <= 0.0 ? NSZeroRect
    : [clip areaOfPictureOfSize: picture seenInArea: area atTime: from
                      frameSize: NSMakeSize(film.width, film.height)];
  if (NSIsEmptyRect(part))
    {
      *error = Problem(_(@"There is nothing of the clip's picture in this "
                         @"area."));
      return nil;
    }
  BOOL begins = from > clip.timelineStart + kSame;
  BOOL ends = to < clip.timelineEnd - kSame;
  if ((begins && ![self canCut: clip atTime: from error: error])
      || (ends && ![self canCut: clip atTime: to error: error]))
    return nil;

  VETimeline *timeline = project.timeline;
  NSString *whole = [[clip.uniqueID copy] autorelease];
  VEEffect *effect = [VEFilmEdits effectHidingPartOfPicture: part];
  NSMutableArray<VECommandBuilder> *steps = [NSMutableArray array];
  /* The end first, so that the effect does not get behind it. */
  if (ends)
    [steps addObject: [[^VECommand *(NSError **problem) {
      (void)problem;
      return [[[VESplitClipCommand alloc] initWithTimeline: timeline
        clipID: whole atTime: to] autorelease];
    } copy] autorelease]];
  [steps addObject: [[^VECommand *(NSError **problem) {
    (void)problem;
    return [[[VEHideAreaCommand alloc] initWithTimeline: timeline
      clipIDs: @[ whole ] effect: effect atTime: begins ? from : 0.0]
      autorelease];
  } copy] autorelease]];
  return [[[VEBatchCommand alloc] initWithName: _(@"Hide Area")
                                      builders: steps] autorelease];
}

/* The effect can be no smaller than this. */
static const double kSmallestHidden = 0.01;

+ (VEEffect *)effectHidingPartOfPicture:(NSRect)part
{
  VEEffect *effect =
    [[VEEffectCatalog freshEffectWithID: @"mosaic"] autorelease];
  [effect setNumber: NSMidX(part) forParameterNamed: @"center-x"];
  [effect setNumber: NSMidY(part) forParameterNamed: @"center-y"];
  [effect setNumber: MAX(kSmallestHidden, NSWidth(part))
    forParameterNamed: @"width"];
  [effect setNumber: MAX(kSmallestHidden, NSHeight(part))
    forParameterNamed: @"height"];
  return effect;
}

@end
