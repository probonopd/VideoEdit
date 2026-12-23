/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Random editing, as somebody does who cuts a film for hours: every edit is
 * undone and redone on the spot, the storyline has to stay in order, and
 * from time to time everything is undone, redone and read back from a file.
 *
 *   t_Soak_Editing [seed] [edits]
 *
 * The seed is printed, so that a failure can be repeated. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEEffect.h"
#import "VETransitionModel.h"
#import "VETimelineMarker.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEAddSoundCommand.h"
#import "VERemoveRangeCommand.h"
#import "VESubtitle.h"
#import "VEClipStateCommand.h"
#import "VETrackStateCommand.h"
#import "VESetProjectValueCommand.h"

#include <stdlib.h>

static double Random(double from, double to)
{
  return from + (to - from) * (random() / (double)RAND_MAX);
}

static id Any(NSArray *list)
{
  return [list count] == 0 ? nil : list[random() % [list count]];
}

/* The state of the film with what does not matter taken out: rounding in
 * the last digits, and the order in which a track lists its clips. */
static id Canonical(id value)
{
  if ([value isKindOfClass: [NSNumber class]])
    return [NSString stringWithFormat: @"%.5f", [value doubleValue] + 1e-9];
  if ([value isKindOfClass: [NSDictionary class]])
    {
      NSMutableDictionary *out = [NSMutableDictionary dictionary];
      for (NSString *key in value)
        out[key] = Canonical(value[key]);
      return out;
    }
  if ([value isKindOfClass: [NSArray class]])
    {
      NSMutableArray *out = [NSMutableArray array];
      for (id entry in value)
        [out addObject: Canonical(entry)];
      if ([[out firstObject] isKindOfClass: [NSDictionary class]]
          && [out firstObject][@"unique-id"] != nil)
        [out sortUsingComparator: ^NSComparisonResult(id a, id b) {
          return [a[@"unique-id"] compare: b[@"unique-id"]];
        }];
      return out;
    }
  return value;
}

static NSDictionary *StateOf(VEProject *project)
{
  return Canonical(@{
    @"timeline": [project.timeline serializedRepresentation],
    @"subtitles": [project.subtitles
      valueForKey: @"serializedRepresentation"] ?: @[],
    @"notes": project.metadata.notes ?: @"",
    @"still": @(project.settings.defaultImageDuration) });
}

/* Where two states differ, to have something to look for. */
static NSString *Difference(id a, id b, NSString *where)
{
  if (a == b || [a isEqual: b])
    return nil;
  if ([a isKindOfClass: [NSDictionary class]]
      && [b isKindOfClass: [NSDictionary class]])
    {
      NSMutableSet *keys = [NSMutableSet setWithArray: [a allKeys]];
      [keys addObjectsFromArray: [b allKeys]];
      for (NSString *key in keys)
        {
          NSString *found = Difference(a[key], b[key],
            [where stringByAppendingFormat: @"/%@", key]);
          if (found != nil)
            return found;
        }
    }
  if ([a isKindOfClass: [NSArray class]] && [b isKindOfClass: [NSArray class]]
      && [a count] == [b count])
    for (NSUInteger i = 0; i < [a count]; i++)
      {
        NSString *found = Difference(a[i], b[i],
          [where stringByAppendingFormat: @"/%lu", (unsigned long)i]);
        if (found != nil)
          return found;
      }
  return [NSString stringWithFormat: @"%@: %@ became %@", where, a, b];
}

/* What is wrong with the film, or nil. */
static NSString *FaultIn(VETimeline *timeline)
{
  NSMutableSet *ids = [NSMutableSet set];
  for (VEClip *clip in [timeline allClips])
    {
      if ([ids containsObject: clip.uniqueID])
        return [NSString stringWithFormat: @"clip %@ is there twice",
                                           clip.uniqueID];
      [ids addObject: clip.uniqueID];
      if (!([clip timelineDuration] > 0.0) || !isfinite([clip timelineDuration]))
        return [NSString stringWithFormat: @"a clip is %g s long",
                                           [clip timelineDuration]];
      if (!(clip.timelineStart > -1e-6))
        return [NSString stringWithFormat: @"a clip starts at %g s",
                                           clip.timelineStart];
      if (clip.sourceIn < -1e-6)
        return [NSString stringWithFormat: @"a clip shows its media from %g s",
                                           clip.sourceIn];
    }
  NSArray<VEClip *> *order = [[[timeline mainTrack] clips]
    sortedArrayUsingComparator: ^NSComparisonResult(VEClip *a, VEClip *b) {
      return a.timelineStart < b.timelineStart ? NSOrderedAscending
        : a.timelineStart > b.timelineStart ? NSOrderedDescending
        : NSOrderedSame;
    }];
  double expected = 0.0;
  for (VEClip *clip in order)
    {
      if (fabs(clip.timelineStart - expected) > 1e-5)
        return [NSString stringWithFormat:
          @"a storyline clip starts at %g s instead of %g s",
          clip.timelineStart, expected];
      expected = clip.timelineEnd - [timeline overlapAfterClip: clip];
    }
  return nil;
}

static VEClip *NewClip(void)
{
  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.sourceIn = Random(0.0, 5.0);
  clip.sourceOut = clip.sourceIn + Random(0.5, 10.0);
  return [clip autorelease];
}

static VEClipStateCommand *Change(VETimeline *timeline, VEClip *clip,
                                  NSString *name, void (^change)(VEClip *))
{
  return [[VEClipStateCommand alloc] initWithTimeline: timeline
                                               clipID: clip.uniqueID
                                                 name: name
                                             mutation: change];
}

/* What a slider of the inspector does to all selected clips at once. */
static VECommand *SliderChange(VETimeline *timeline, NSArray *clipIDs,
                               double value)
{
  NSMutableArray *changes = [NSMutableArray array];
  for (NSString *clipID in clipIDs)
    {
      VEClipStateCommand *change =
        Change(timeline, [timeline clipWithID: clipID], @"Opacity",
               ^(VEClip *c) { c.opacity = value; });
      change.coalescingKey = @"opacity";
      [changes addObject: change];
      [change release];
    }
  return [[VEGroupCommand alloc] initWithName: @"Opacity" commands: changes];
}

static NSArray *SomeClips(VETimeline *timeline)
{
  NSMutableArray *clipIDs = [NSMutableArray array];
  for (VEClip *clip in [timeline allClips])
    if (random() % 4 == 0 || [clipIDs count] == 0)
      [clipIDs addObject: clip.uniqueID];
  return clipIDs;
}

/* An owned command, or nil when there is nothing it could work on. */
static VECommand *RandomEdit(VEProject *project)
{
  VETimeline *timeline = project.timeline;
  VEClip *clip = Any([timeline allClips]);
  VETrack *track = Any([timeline tracks]);
  double time = Random(0.0, [timeline totalDuration] + 2.0);
  NSInteger kind = random() % 26;
  if (clip == nil || ([[timeline allClips] count] < 5 && kind > 3))
    kind = random() % 3;
  if ([[timeline allClips] count] > 60 && kind < 3)
    kind = 3;

  switch (kind)
    {
      case 0:
        return [[VEAddClipsCommand alloc] initWithTimeline: timeline
                                                     clips: @[ NewClip(), NewClip() ]
                                              insertAtTime: time];
      case 1:
        return [[VEAddClipsCommand alloc] initWithTimeline: timeline
                                                     clips: @[ NewClip() ]
                                             onTrackWithID: track.uniqueID
                                                    atTime: time];
      case 2:
        return [[VEAddClipsCommand alloc] initWithTimeline: timeline
                                                     clips: @[ NewClip() ]];
      case 3:
        {
          VEClip *other = Any([timeline allClips]);
          NSSet *both = [NSSet setWithObjects: clip.uniqueID, other.uniqueID, nil];
          return [[VERemoveClipsCommand alloc] initWithTimeline: timeline
                                                        clipIDs: [both allObjects]];
        }
      case 4:
      case 5:
        {
          VEMoveClipCommand *move =
            [[VEMoveClipCommand alloc] initWithTimeline: timeline
                                                 clipID: clip.uniqueID
                                          toTrackWithID: track.uniqueID
                                                 atTime: time];
          if (random() % 2)
            move.companionIDs = @[ [(VEClip *)Any([timeline allClips]) uniqueID],
                                   [(VEClip *)Any([timeline allClips]) uniqueID] ];
          return move;
        }
      case 6:
      case 7:
        return [[VETrimClipCommand alloc]
          initWithTimeline: timeline
                    clipID: clip.uniqueID
                      edge: random() % 2 ? VETrimEdgeLeft : VETrimEdgeRight
            toBoundaryTime: clip.timelineStart
                            + Random(-0.2, 1.2) * [clip timelineDuration]];
      case 8:
      case 9:
        return [[VESplitClipCommand alloc]
          initWithTimeline: timeline
                    clipID: clip.uniqueID
                    atTime: clip.timelineStart
                            + Random(0.05, 0.95) * [clip timelineDuration]];
      case 10:
        return [[VEDuplicateClipsCommand alloc] initWithTimeline: timeline
                                                         clipIDs: @[ clip.uniqueID ]];
      case 11:
        return [[VESetSpeedCommand alloc] initWithTimeline: timeline
                                                    clipID: clip.uniqueID
                                                     value: Random(0.25, 8.0)];
      case 12:
        return [[VESetVolumeCommand alloc] initWithTimeline: timeline
                                                     clipID: clip.uniqueID
                                                      value: Random(0.0, 1.0)];
      case 13:
        return [[VEAddTransitionCommand alloc]
          initWithTimeline: timeline
                    clipID: clip.uniqueID
                      edge: random() % 2 ? VETransitionEdgeIn : VETransitionEdgeOut
            transitionType: @"dissolve"
           durationSeconds: Random(0.2, 3.0)];
      case 14:
        return [[VERemoveTransitionCommand alloc]
          initWithTimeline: timeline
                    clipID: clip.uniqueID
                      edge: random() % 2 ? VETransitionEdgeIn : VETransitionEdgeOut];
      case 15:
        if ([[timeline tracks] count] > 8)
          return [[VERemoveTrackCommand alloc] initWithTimeline: timeline
                                                        trackID: track.uniqueID];
        return [[VEAddTrackCommand alloc]
          initWithTimeline: timeline
                      kind: random() % 2 ? VETrackKindOverlay : VETrackKindMusic
                 mediaType: VETrackMediaTypeVideo];
      case 16:
        return [[VERippleDeleteCommand alloc] initWithTimeline: timeline
                                                        clipID: clip.uniqueID];
      case 17:
        return [[VEAddMarkerCommand alloc] initWithTimeline: timeline
                                                       time: time
                                                      label: @"Here"];
      case 18:
        {
          double fade = Random(0.0, 2.0);
          BOOL backwards = random() % 2;
          return Change(timeline, clip, @"Fade", ^(VEClip *c) {
            c.fadeInSeconds = fade;
            c.reversed = backwards;
            c.muted = backwards;
          });
        }
      case 19:
        return SliderChange(timeline, SomeClips(timeline), Random(0.0, 1.0));
      case 20:
        return [[VESetProjectValueCommand alloc]
          initWithProject: project
                  keyPath: @"settings.defaultImageDuration"
                    value: @(Random(1.0, 9.0))
                     name: @"Still Duration"];
      case 21:
        return [[VESetProjectValueCommand alloc]
          initWithProject: project
                  keyPath: @"metadata.notes"
                    value: [NSString stringWithFormat: @"%ld", random()]
                     name: @"Notes"];
      case 22:
        {
          VEAddSoundCommand *add =
            [[VEAddSoundCommand alloc] initWithTimeline: timeline
                                                  clips: @[ NewClip() ]
                                       preferredTrackID: track.kind == VETrackKindMain
                                                         ? nil : track.uniqueID
                                                 atTime: time
                                                   name: @"Add Title"];
          if (random() % 2)
            add.trackKind = VETrackKindTitles;
          return add;
        }
      case 23:
        return [[VERemoveRangeCommand alloc]
          initWithProject: project from: time to: time + Random(0.05, 6.0)
                closesGap: random() % 2];
      default:
        {
          double level = Random(0.0, 1.0);
          return Change(timeline, clip, @"Effect", ^(VEClip *c) {
            [c.effects addObject: [VEEffect effectWithID: @"brightness"
                                                  params: @{ @"level": @(level) }]];
            [c.effects lastObject].enabled = level > 0.5;
            [c.effects exchangeObjectAtIndex: 0
                           withObjectAtIndex: [c.effects count] - 1];
            [c.volumeKeyframes setValue: level atTime: level];
          });
        }
    }
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  unsigned seed = argc > 1 ? (unsigned)atoi(argv[1]) : 20261222;
  int edits = argc > 2 ? atoi(argv[2]) : 2000;
  srandom(seed);
  printf("seed %u, %d edits\n", seed, edits);

  VEProject *project = [[VEProject alloc] init];
  VETimeline *timeline = project.timeline;
  VECommandStack *stack = [[VECommandStack alloc] init];
  for (int i = 0; i < 10; i++)
    [project addSubtitle: [VESubtitle subtitleWithStart: i * 6.0
                                                    end: i * 6.0 + 4.0
                                                   text: @"Hello"]];
  NSDictionary *empty = [StateOf(project) retain];
  NSString *wrong = nil;
  int done = 0;

  for (int i = 0; i < edits && wrong == nil; i++)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      NSDictionary *before = StateOf(project);
      VECommand *command = RandomEdit(project);
      BOOL executed = [stack executeCommand: command];
      NSDictionary *after = StateOf(project);
      NSString *fault = FaultIn(timeline);
      NSString *problem = nil;

      if (fault != nil)
        problem = fault;
      else if (!executed && ![before isEqual: after])
        problem = @"was refused but changed the film";
      else if (executed)
        {
          done++;
          /* Undone and redone as a command: the stack may have merged it
           * into the one before. */
          [command undo];
          if (![before isEqual: StateOf(project)])
            problem = @"is not undone";
          [command redo];
          if (problem == nil && ![after isEqual: StateOf(project)])
            problem = @"is not redone";
          if (problem == nil && FaultIn(timeline) != nil)
            problem = FaultIn(timeline);
        }
      if (problem == nil && i % 10 == 9 && [[timeline allClips] count] > 0)
        {
          /* A slider dragged twice: a step for each drag. */
          NSArray *clipIDs = SomeClips(timeline);
          NSDictionary *states[3] = { after, nil, nil };
          for (int drag = 1; drag < 3; drag++)
            {
              [stack endCoalescing];
              for (int move = 0; move < 4; move++)
                {
                  VECommand *change =
                    SliderChange(timeline, clipIDs, Random(0.0, 0.9));
                  [stack executeCommand: change];
                  [change release];
                }
              states[drag] = StateOf(project);
            }
          [stack endCoalescing];
          for (int drag = 1; drag >= 0; drag--)
            {
              [stack undo];
              if (![states[drag] isEqual: StateOf(project)])
                problem = @"was followed by a drag that is not one step";
            }
          for (int drag = 1; drag < 3; drag++)
            {
              [stack redo];
              if (![states[drag] isEqual: StateOf(project)])
                problem = [NSString stringWithFormat:
                  @"was followed by a drag that is not redone, %@",
                  Difference(states[drag], StateOf(project), @"")];
            }
          after = states[2];
        }
      if (problem == nil && i % 100 == 99)
        {
          /* All the way back and forth, and through a file. */
          int steps = 0;
          while (stack.canUndo)
            {
              [stack undo];
              steps++;
            }
          if (![empty isEqual: StateOf(project)])
            problem = @"was the last before undoing all did not give an empty film";
          while (steps-- > 0)
            [stack redo];
          if (problem == nil && ![after isEqual: StateOf(project)])
            problem = @"was the last before redoing all gave another film";
          VEProject *back =
            [VEProject projectWithPlist: [project plistRepresentation]];
          if (problem == nil && ![after isEqual: StateOf(back)])
            problem = [NSString stringWithFormat:
              @"was the last before the file gave another film, %@",
              Difference(after, StateOf(back), @"")];
          [back release];
        }
      if (problem != nil)
        wrong = [[NSString alloc] initWithFormat: @"edit %d, %@ (%@), %@",
                                  i, command.name, [command class], problem];
      [command release];
      [pool release];
    }

  PASS(wrong == nil, "%d random edits undo, redo and reload (%s)", done,
       wrong != nil ? [wrong UTF8String] : "all of them");
  PASS(done > edits / 2, "most of the edits did something (%d of %d)",
       done, edits);

  [empty release];
  [stack release];
  [project release];
  [arp release];
  return 0;
}
