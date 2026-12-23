/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A clip that plays faster or slower changes its length. What lies behind
 * it has to follow: the storyline, the titles and music placed over it,
 * and on the other tracks the clips it would otherwise run into. Several
 * clips changed together are one step, and undo puts everything back
 * exactly, however often it is repeated. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEClipStateCommand.h"
#import "VETimelinePasteboard.h"

static VEClip *addClip(VETimeline *timeline, VETrackKind kind, double start,
                       double length)
{
  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.sourceOut = length;
  clip.timelineStart = start;
  if (kind == VETrackKindMain)
    [timeline appendClipsToMain: @[ clip ]];
  else
    [[timeline trackForKind: kind] addClip: clip];
  return [clip autorelease];
}

static NSString *describe(VETimeline *timeline, VETrackKind kind)
{
  NSMutableArray *parts = [NSMutableArray array];
  for (VEClip *clip in [timeline trackForKind: kind].clips)
    [parts addObject: [NSString stringWithFormat: @"%g-%g",
                       clip.timelineStart, clip.timelineEnd]];
  return [parts componentsJoinedByString: @" "];
}

static VECommand *speedOf(VETimeline *timeline, NSArray *clips, double speed)
{
  NSMutableArray *parts = [NSMutableArray array];
  for (VEClip *clip in clips)
    [parts addObject: [[[VEClipStateCommand alloc]
      initWithTimeline: timeline clipID: clip.uniqueID name: @"Speed"
              mutation: ^(VEClip *target) { target.speed = speed; }]
        autorelease]];
  return [[[VEGroupCommand alloc] initWithName: @"Speed"
                                      commands: parts] autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [VETimelinePasteboard setPasteboardName:
    [NSString stringWithFormat: @"VideoEditTest%d", getpid()]];

  VETimeline *timeline = [[VETimeline new] autorelease];
  VEClip *a = addClip(timeline, VETrackKindMain, 0, 4);
  VEClip *b = addClip(timeline, VETrackKindMain, 4, 6);
  addClip(timeline, VETrackKindMain, 10, 2);
  addClip(timeline, VETrackKindTitles, 1, 2);
  addClip(timeline, VETrackKindTitles, 10, 1);
  addClip(timeline, VETrackKindMusic, 0, 12);
  VECommandStack *stack = [[VECommandStack new] autorelease];

  PASS([stack executeCommand: speedOf(timeline, @[ a, b ], 2.0)],
       "two clips change their speed together");
  PASS_EQUAL(describe(timeline, VETrackKindMain), @"0-2 2-5 5-7",
             "the clips behind them move along");
  PASS_EQUAL(describe(timeline, VETrackKindTitles), @"1-3 5-6",
             "a title stays over its picture");
  PASS_EQUAL(describe(timeline, VETrackKindMusic), @"0-12",
             "music that started earlier stays where it is");

  for (int i = 0; i < 2; i++)
    {
      [stack undo];
      PASS_EQUAL(describe(timeline, VETrackKindMain), @"0-4 4-10 10-12",
                 "one undo takes back both");
      PASS_EQUAL(describe(timeline, VETrackKindTitles), @"1-3 10-11",
                 "and puts the title back");
      [stack redo];
      PASS_EQUAL(describe(timeline, VETrackKindMain), @"0-2 2-5 5-7",
                 "redo repeats it");
      PASS_EQUAL(describe(timeline, VETrackKindTitles), @"1-3 5-6",
                 "with the title");
    }

  /* The other command for the speed does the same. */
  VESetSpeedCommand *slower =
    [[[VESetSpeedCommand alloc] initWithTimeline: timeline
                                          clipID: a.uniqueID
                                           value: 0.5] autorelease];
  [stack executeCommand: slower];
  PASS_EQUAL(describe(timeline, VETrackKindTitles), @"1-3 11-12",
             "the speed command moves the title too");
  [stack undo];
  PASS_EQUAL(describe(timeline, VETrackKindTitles), @"1-3 5-6",
             "and takes it back");

  /* Redo after a removal was undone meets copies of the clips. */
  VEClip *extra = addClip(timeline, VETrackKindMusic, 13, 2);
  addClip(timeline, VETrackKindMusic, 15, 1);
  [stack executeCommand: speedOf(timeline, @[ extra ], 0.5)];
  PASS_EQUAL(describe(timeline, VETrackKindMusic), @"0-12 13-17 17-18",
             "beside the storyline the next clip makes room");
  [stack executeCommand: [[[VERemoveClipsCommand alloc]
    initWithTimeline: timeline clipIDs: @[ extra.uniqueID ]] autorelease]];
  [stack undo];
  [stack undo];
  PASS_EQUAL(describe(timeline, VETrackKindMusic), @"0-12 13-15 15-16",
             "undo gives it its place back");
  [stack redo];
  PASS_EQUAL(describe(timeline, VETrackKindMusic), @"0-12 13-17 17-18",
             "redo works on a clip that was removed and brought back");

  [VETimelinePasteboard copyClips: @[ a ]];
  NSArray<VEClip *> *pasted = [VETimelinePasteboard clipsFromPasteboard];
  if ([pasted count] == 1)
    PASS(![[pasted[0] uniqueID] isEqualToString: a.uniqueID],
         "a pasted clip is a clip of its own");

  [arp release];
  return 0;
}
