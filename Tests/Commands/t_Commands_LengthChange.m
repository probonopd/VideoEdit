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
#include <unistd.h>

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

static VETimeline *filmWithTwoTitles(void)
{
  VETimeline *timeline = [[VETimeline new] autorelease];
  addClip(timeline, VETrackKindMain, 0, 10);
  addClip(timeline, VETrackKindMain, 10, 10);
  addClip(timeline, VETrackKindTitles, 5, 4);
  addClip(timeline, VETrackKindTitles, 10.5, 1.5);
  addClip(timeline, VETrackKindTitles, 12, 1);
  addClip(timeline, VETrackKindTitles, 17, 1);
  return timeline;
}

static VECommand *trimTo(VETimeline *timeline, double end)
{
  return [[[VETrimClipCommand alloc] initWithTimeline: timeline
    clipID: timeline.mainTrack.clips[0].uniqueID edge: VETrimEdgeRight
    toBoundaryTime: end] autorelease];
}

@interface Listener : NSObject
{
@public
  NSUInteger count;
}
@end
@implementation Listener
- (void)gaveWay:(NSNotification *)notification
{
  count += [[notification userInfo] count];
}
@end

/* What moves along with the picture must not end up under or over a clip
 * that it was beside. */
static void testNoNewOverlaps(void)
{
  Listener *listener = [[Listener new] autorelease];
  [[NSNotificationCenter defaultCenter] addObserver: listener
    selector: @selector(gaveWay:) name: VEClipsGaveWayNotification object: nil];

  VETimeline *film = filmWithTwoTitles();
  VECommandStack *stack = [[VECommandStack new] autorelease];
  [stack executeCommand: trimTo(film, 5.0)];
  PASS_EQUAL(describe(film, VETrackKindTitles), @"5-9 9-10.5 10.5-11.5 12-13",
             "after a trim each clip begins no earlier than the one before "
             "it ends");
  PASS(listener->count == 2, "and who listens learns which gave way");
  [stack undo];
  PASS_EQUAL(describe(film, VETrackKindTitles), @"5-9 10.5-12 12-13 17-18",
             "undo");
  [stack redo];
  PASS_EQUAL(describe(film, VETrackKindTitles), @"5-9 9-10.5 10.5-11.5 12-13",
             "redo");
  [stack undo];
  listener->count = 0;
  [stack executeCommand: trimTo(film, 9.5)];
  PASS_EQUAL(describe(film, VETrackKindTitles), @"5-9 10-11.5 11.5-12.5 16.5-17.5",
             "where there is room they stay over their pictures");
  PASS(listener->count == 0, "and nobody hears of it");
  [stack undo];
  [stack executeCommand: speedOf(film, @[ film.mainTrack.clips[0] ], 2.0)];
  PASS_EQUAL(describe(film, VETrackKindTitles), @"2.5-6.5 6.5-8 8-9 12-13",
             "after a change of speed the same");
  [stack undo];
  PASS_EQUAL(describe(film, VETrackKindTitles), @"5-9 10.5-12 12-13 17-18",
             "undo");

  /* Put over each other on purpose they stay so. */
  film = filmWithTwoTitles();
  VEClip *over = addClip(film, VETrackKindTitles, 11, 0.5);
  [stack executeCommand: trimTo(film, 5.0)];
  PASS(over.timelineStart == 9.5,
       "a clip that lay over another goes on doing so");

  /* A removal: the title over the picture that is gone meets the next. */
  film = [[VETimeline new] autorelease];
  addClip(film, VETrackKindMain, 0, 4);
  VEClip *gone = addClip(film, VETrackKindMain, 4, 4);
  addClip(film, VETrackKindMain, 8, 4);
  addClip(film, VETrackKindTitles, 5, 2);
  addClip(film, VETrackKindTitles, 8, 2);
  [stack executeCommand: [[[VERemoveClipsCommand alloc]
    initWithTimeline: film clipIDs: @[ gone.uniqueID ]] autorelease]];
  PASS_EQUAL(describe(film, VETrackKindTitles), @"4-6 6-8",
             "after a removal they follow one another");

  /* Another order of the pictures is another order of their titles. */
  film = [[VETimeline new] autorelease];
  VEClip *first = addClip(film, VETrackKindMain, 0, 4);
  addClip(film, VETrackKindMain, 4, 4);
  addClip(film, VETrackKindTitles, 1, 2);
  addClip(film, VETrackKindTitles, 5, 2);
  [stack executeCommand: [[[VEMoveClipCommand alloc]
    initWithTimeline: film clipID: first.uniqueID
       toTrackWithID: film.mainTrack.uniqueID atTime: 8.0] autorelease]];
  NSArray *starts = [[film trackForKind: VETrackKindTitles].clips
                      valueForKey: @"timelineStart"];
  PASS_EQUAL([starts sortedArrayUsingSelector: @selector(compare:)],
             (@[ @1, @5 ]), "titles change places with their pictures");
  [[NSNotificationCenter defaultCenter] removeObserver: listener];
}

static VECommand *sliderAt(VETimeline *timeline, NSArray *clips, double speed)
{
  NSMutableArray *parts = [NSMutableArray array];
  for (VEClip *clip in clips)
    {
      VEClipStateCommand *part = [[[VEClipStateCommand alloc]
        initWithTimeline: timeline clipID: clip.uniqueID name: @"Speed"
                mutation: ^(VEClip *target) { target.speed = speed; }]
          autorelease];
      part.coalescingKey = @"speed";
      [parts addObject: part];
    }
  return [parts count] == 1 ? parts[0]
    : [[[VEGroupCommand alloc] initWithName: @"Speed"
                                   commands: parts] autorelease];
}

/* A slider that is dragged there and back is one step, and the film is as
 * if it had been put to its last place at once. */
static void testSliderThereAndBack(void)
{
  for (int count = 1; count <= 2; count++)
    {
      VETimeline *film = filmWithTwoTitles();
      NSArray *clips = [film.mainTrack.clips
                         subarrayWithRange: NSMakeRange(0, count)];
      VECommandStack *stack = [[VECommandStack new] autorelease];
      for (NSNumber *speed in @[ @2.0, @4.0, @1.6, @1.0 ])
        [stack executeCommand: sliderAt(film, clips, [speed doubleValue])];
      PASS_EQUAL(describe(film, VETrackKindTitles),
                 @"5-9 10.5-12 12-13 17-18",
                 "%d clips: back at its old speed the film is as before",
                 count);
      [stack undo];
      for (NSNumber *speed in @[ @4.0, @2.0 ])
        [stack executeCommand: sliderAt(film, clips, [speed doubleValue])];
      NSString *dragged = describe(film, VETrackKindTitles);
      VETimeline *other = filmWithTwoTitles();
      [[[VECommandStack new] autorelease] executeCommand: sliderAt(other,
        [other.mainTrack.clips subarrayWithRange: NSMakeRange(0, count)],
        2.0)];
      PASS_EQUAL(dragged, describe(other, VETrackKindTitles),
                 "at another as if set at once");
      [stack undo];
      PASS_EQUAL(describe(film, VETrackKindTitles),
                 @"5-9 10.5-12 12-13 17-18", "undo");
      PASS_EQUAL(describe(film, VETrackKindMain), @"0-10 10-20", "");
      [stack redo];
      PASS_EQUAL(describe(film, VETrackKindTitles), dragged, "redo");
    }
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
  PASS_EQUAL(describe(timeline, VETrackKindTitles), @"0.5-2.5 5-6",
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
      PASS_EQUAL(describe(timeline, VETrackKindTitles), @"0.5-2.5 5-6",
                 "with the title");
    }

  /* The other command for the speed does the same. */
  VESetSpeedCommand *slower =
    [[[VESetSpeedCommand alloc] initWithTimeline: timeline
                                          clipID: a.uniqueID
                                           value: 0.5] autorelease];
  [stack executeCommand: slower];
  PASS_EQUAL(describe(timeline, VETrackKindTitles), @"2-4 11-12",
             "the speed command moves the title too");
  [stack undo];
  PASS_EQUAL(describe(timeline, VETrackKindTitles), @"0.5-2.5 5-6",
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

  testNoNewOverlaps();
  testSliderThereAndBack();

  [arp release];
  return 0;
}
