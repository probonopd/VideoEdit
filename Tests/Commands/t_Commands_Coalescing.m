/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A slider sends many values while it is dragged: they are one undo step,
 * and the next drag is another one, also when several clips follow the same
 * slider, and for the settings of the project. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEClipStateCommand.h"
#import "VESetProjectValueCommand.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VETransitionModel.h"

static VEProject *project;
static VECommandStack *stack;

static VECommand *volume(VEClip *clip, double value)
{
  VEClipStateCommand *command = [[[VEClipStateCommand alloc]
    initWithTimeline: project.timeline clipID: clip.uniqueID name: @"Volume"
            mutation: ^(VEClip *target) { target.volume = value; }]
      autorelease];
  command.coalescingKey = @"volume";
  return command;
}

static VECommand *both(VEClip *one, VEClip *other, double value)
{
  return [[[VEGroupCommand alloc] initWithName: @"Volume"
    commands: @[ volume(one, value), volume(other, value) ]] autorelease];
}

static VECommand *dissolve(VEClip *clip, double seconds)
{
  return [[[VEAddTransitionCommand alloc]
    initWithTimeline: project.timeline clipID: clip.uniqueID
                edge: VETransitionEdgeOut
      transitionType: VETransitionDissolve
     durationSeconds: seconds] autorelease];
}

static VECommand *imageDuration(double seconds)
{
  return [[[VESetProjectValueCommand alloc]
    initWithProject: project
            keyPath: @"settings.defaultImageDuration"
              value: @(seconds) name: @"Duration of Stills"] autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  project = [VEProject new];
  stack = [VECommandStack new];
  VEClip *first = [[VEClip clipWithAssetID: @"a"] autorelease];
  VEClip *second = [[VEClip clipWithAssetID: @"b"] autorelease];
  first.sourceOut = second.sourceOut = 6.0;
  [project.timeline appendClipsToMain: @[ first, second ]];

  [stack executeCommand: volume(first, 0.8)];
  [stack executeCommand: volume(first, 0.6)];
  [stack endCoalescing];
  [stack executeCommand: volume(first, 0.4)];
  [stack executeCommand: volume(first, 0.2)];
  [stack undo];
  PASS(first.volume == 0.6, "undo takes back one drag (%g)", first.volume);
  [stack undo];
  PASS(first.volume == 1.0 && ![stack canUndo], "and then the other (%g)",
       first.volume);
  [stack redo];
  [stack redo];
  PASS(first.volume == 0.2, "both can be done again (%g)", first.volume);
  [stack undo];
  [stack executeCommand: volume(first, 0.5)];
  [stack undo];
  PASS(first.volume == 0.6,
       "a change after an undo is never part of the step before it (%g)",
       first.volume);
  [stack undo];
  [stack removeAllCommands];

  second.volume = 0.9;
  [stack executeCommand: both(first, second, 0.7)];
  [stack executeCommand: both(first, second, 0.5)];
  [stack undo];
  PASS(first.volume == 1.0 && second.volume == 0.9 && ![stack canUndo],
       "several clips on one slider are one step, each with its own value");
  [stack redo];
  PASS(first.volume == 0.5 && second.volume == 0.5, "also done again");
  [stack executeCommand: both(second, first, 0.3)];
  [stack undo];
  PASS(first.volume == 0.5 && second.volume == 0.5,
       "other clips are another step");
  [stack undo];
  [stack removeAllCommands];

  VEClip *third = [[VEClip clipWithAssetID: @"c"] autorelease];
  third.sourceOut = 6.0;
  [project.timeline appendClipsToMain: @[ third ]];
  first.volume = second.volume = third.volume = 1.0;
  [stack executeCommand: both(first, second, 0.7)];
  [stack executeCommand: both(first, third, 0.5)];
  [stack undo];
  PASS(first.volume == 0.7 && second.volume == 0.7 && third.volume == 1.0,
       "so is a selection that only begins with the same clip");
  [stack undo];
  [stack removeAllCommands];

  [stack executeCommand: dissolve(first, 1.0)];
  [stack executeCommand: dissolve(first, 2.0)];
  [stack executeCommand: dissolve(first, 1.5)];
  PASS(first.transitionOut.durationSeconds == 1.5
       && fabs(second.timelineStart - 4.5) < 1e-6,
       "a dissolve is as long as it was dragged (%g)", second.timelineStart);
  [stack undo];
  PASS(first.transitionOut == nil && ![stack canUndo]
       && fabs(second.timelineStart - 6.0) < 1e-6,
       "undo takes the whole drag back (%g)", second.timelineStart);
  [stack redo];
  PASS(first.transitionOut.durationSeconds == 1.5
       && fabs(second.timelineStart - 4.5) < 1e-6,
       "redo repeats where it ended (%g, %g)",
       first.transitionOut.durationSeconds, second.timelineStart);
  [stack undo];
  PASS(first.transitionOut == nil, "and undo works again");
  [stack removeAllCommands];

  double before = project.settings.defaultImageDuration;
  [stack executeCommand: imageDuration(before + 1.0)];
  [stack executeCommand: imageDuration(before + 2.0)];
  PASS(project.settings.defaultImageDuration == before + 2.0,
       "a setting of the project is changed");
  [stack undo];
  PASS(project.settings.defaultImageDuration == before
       && ![stack canUndo], "and taken back in one step");
  [stack redo];
  PASS(project.settings.defaultImageDuration == before + 2.0,
       "and repeated");

  [stack release];
  [project release];
  [arp release];
  return 0;
}
