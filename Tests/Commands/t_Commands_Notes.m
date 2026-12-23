/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Markers, subtitles, titles and sounds belong to a moment of the picture.
 * When the storyline becomes shorter or longer or gets another order, they
 * go along, in the same step for undo. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEClip.h"
#import "VEClipStateCommand.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEShortenWaitingCommand.h"
#import "VESubtitle.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"

static VEProject *project = nil;
static VETimeline *timeline = nil;
static VECommandStack *stack = nil;

/* a 0-10 and b 10-20 of two files, c 20-30 of the first again. Markers at 2,
 * 6, 10, 15 and 25; subtitles at 1-3, 5-7, 9-11 and 21-22; titles at 6-8 and
 * 15-16; music under all of it. */
static void makeFilm(void)
{
  [project release];
  [stack release];
  project = [VEProject new];
  stack = [VECommandStack new];
  timeline = project.timeline;
  NSMutableArray *clips = [NSMutableArray array];
  NSString *names[] = { @"a", @"b", @"c" };
  for (int i = 0; i < 3; i++)
    {
      VEClip *clip = [[VEClip clipWithAssetID: i == 1 ? @"y" : @"x"]
                       autorelease];
      clip.uniqueID = names[i];
      clip.sourceIn = i * 10.0;
      clip.sourceOut = i * 10.0 + 10.0;
      [clips addObject: clip];
    }
  [timeline appendClipsToMain: clips];
  for (NSNumber *time in @[ @2, @6, @10, @15, @25 ])
    [timeline addMarker: [VETimelineMarker
      markerWithTime: [time doubleValue] label: @"" color: nil]];
  for (NSArray *times in @[ @[ @1, @3 ], @[ @5, @7 ], @[ @9, @11 ],
                            @[ @21, @22 ] ])
    [project addSubtitle: [VESubtitle
      subtitleWithStart: [times[0] doubleValue] end: [times[1] doubleValue]
                   text: @"words"]];
  double titles[][2] = { { 6, 2 }, { 15, 1 } };
  for (int i = 0; i < 2; i++)
    {
      VEClip *title = [[VEClip titleClipWithText: @"T"
                                 durationSeconds: titles[i][1]] autorelease];
      title.timelineStart = titles[i][0];
      [[timeline trackForKind: VETrackKindTitles] addClip: title];
    }
  VEClip *music = [[VEClip clipWithAssetID: @"song"] autorelease];
  music.sourceOut = 40.0;
  [[timeline trackForKind: VETrackKindMusic] addClip: music];
}

static NSString *film(void)
{
  NSMutableArray *markers = [NSMutableArray array];
  for (VETimelineMarker *marker in [timeline markersInTimeOrder])
    [markers addObject: [NSString stringWithFormat: @"%g", marker.time]];
  NSMutableArray *subtitles = [NSMutableArray array];
  for (VESubtitle *line in project.subtitles)
    [subtitles addObject: [NSString stringWithFormat: @"%g-%g",
                            line.startTime, line.endTime]];
  NSMutableArray *titles = [NSMutableArray array];
  for (VEClip *clip in [timeline trackForKind: VETrackKindTitles].clips)
    [titles addObject: [NSString stringWithFormat: @"%g-%g",
                         clip.timelineStart, clip.timelineEnd]];
  return [NSString stringWithFormat: @"%@ | %@ | %@",
    [markers componentsJoinedByString: @" "],
    [subtitles componentsJoinedByString: @" "],
    [titles componentsJoinedByString: @" "]];
}

static NSString * const whole =
  @"2 6 10 15 25 | 1-3 5-7 9-11 21-22 | 6-8 15-16";

/* Done, undone, done again and undone again. */
static void does(NSString *what, VECommand *command, NSString *expected)
{
  NSDictionary *before = [project plistRepresentation];
  PASS([stack executeCommand: command], "%s", [what UTF8String]);
  PASS_EQUAL(film(), expected, "%s: what belongs to a picture goes along",
             [what UTF8String]);
  PASS([timeline trackForKind: VETrackKindMusic].clips[0].timelineStart == 0.0,
       "%s: music that begins with the film stays", [what UTF8String]);
  NSDictionary *after = [project plistRepresentation];
  for (int i = 0; i < 2; i++)
    {
      [stack undo];
      PASS([[project plistRepresentation] isEqual: before]
           && [film() isEqual: whole], "%s: undone", [what UTF8String]);
      [stack redo];
      PASS([[project plistRepresentation] isEqual: after], "%s: redone",
           [what UTF8String]);
    }
}

static VECommand *trim(NSString *clip, VETrimEdge edge, double time)
{
  return [[[VETrimClipCommand alloc] initWithTimeline: timeline clipID: clip
    edge: edge toBoundaryTime: time] autorelease];
}

static VECommand *shorten(double speed)
{
  return [[[VEShortenWaitingCommand alloc] initWithTimeline: timeline
    clipID: @"a" soundIDs: @[] ranges: @[ @[ @1.5, @2.5 ], @[ @5.5, @8.5 ] ]
    speed: speed] autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  makeFilm();
  does(@"Trimming the end of a clip", trim(@"a", VETrimEdgeRight, 5.5),
       @"2 5.5 5.5 10.5 20.5 | 1-3 5-5.5 5.5-6.5 16.5-17.5 | 5.5-7.5 10.5-11.5");
  makeFilm();
  does(@"Trimming its beginning", trim(@"a", VETrimEdgeLeft, 4.0),
       @"0 2 6 11 21 | 1-3 5-7 17-18 | 2-4 11-12");
  makeFilm();
  does(@"Ripple Delete", [[[VERippleDeleteCommand alloc]
    initWithTimeline: timeline clipID: @"b"] autorelease],
       @"2 6 10 10 15 | 1-3 5-7 9-10 11-12 | 6-8 10-11");
  makeFilm();
  does(@"Deleting the last clip", [[[VERemoveClipsCommand alloc]
    initWithTimeline: timeline clipIDs: @[ @"c" ]] autorelease],
       @"2 6 10 15 20 | 1-3 5-7 9-11 | 6-8 15-16");
  makeFilm();
  does(@"Cutting waiting out", shorten(0.0),
       @"1.5 4.5 6 11 21 | 1-2 4-4.5 5-7 17-18 | 4.5-6.5 11-12");
  makeFilm();
  does(@"Speeding waiting up", shorten(2.0),
       @"1.75 5.25 8 13 23 | 1-2.5 4.5-5.75 7-9 19-20 | 5.25-7.25 13-14");
  makeFilm();
  does(@"Another speed", [[[VESetSpeedCommand alloc]
    initWithTimeline: timeline clipID: @"a" value: 2.0] autorelease],
       @"1 3 5 10 20 | 0.5-1.5 2.5-3.5 4.5-6 16-17 | 3-5 10-11");
  makeFilm();
  does(@"A state command for the speed", [[[VEClipStateCommand alloc]
    initWithTimeline: timeline clipID: @"a" name: @"Speed"
            mutation: ^(VEClip *clip) { clip.speed = 2.0; }] autorelease],
       @"1 3 5 10 20 | 0.5-1.5 2.5-3.5 4.5-6 16-17 | 3-5 10-11");
  makeFilm();
  does(@"Another order", [[[VEMoveClipCommand alloc]
    initWithTimeline: timeline clipID: @"a"
       toTrackWithID: timeline.mainTrack.uniqueID atTime: 25.0] autorelease],
       @"0 5 15 22 26 | 11-12 21-23 25-27 29-31 | 5-6 26-28");
  makeFilm();
  VEClip *fresh = [[VEClip clipWithAssetID: @"z"] autorelease];
  fresh.sourceOut = 5.0;
  does(@"Inserting", [[[VEAddClipsCommand alloc] initWithTimeline: timeline
    clips: @[ fresh ] insertAtTime: 10.0] autorelease],
       @"2 6 15 20 30 | 1-3 5-7 9-11 26-27 | 6-8 20-21");
  makeFilm();
  does(@"A dissolve", [[[VEAddTransitionCommand alloc]
    initWithTimeline: timeline clipID: @"a" edge: VETransitionEdgeOut
      transitionType: VETransitionDissolve durationSeconds: 1.0] autorelease],
       @"2 6 9 14 24 | 1-3 5-7 9-11 20-21 | 6-8 14-15");
  makeFilm();
  does(@"Appending", [[[VEAddClipsCommand alloc] initWithTimeline: timeline
    clips: @[ fresh ]] autorelease], whole);
  makeFilm();
  does(@"Splitting", [[[VESplitClipCommand alloc] initWithTimeline: timeline
    clipID: @"a" atTime: 4.0] autorelease], whole);

  /* A slider on its way, and no picture left. */
  makeFilm();
  for (NSNumber *speed in @[ @2, @8, @1 ])
    [stack executeCommand: [[[VESetSpeedCommand alloc]
      initWithTimeline: timeline clipID: @"a" value: [speed doubleValue]]
      autorelease]];
  PASS_EQUAL(film(), whole, "a slider there and back changes nothing");
  makeFilm();
  [stack executeCommand: [[[VERemoveClipsCommand alloc]
    initWithTimeline: timeline clipIDs: @[ @"a", @"b", @"c" ]] autorelease]];
  PASS_EQUAL(film(), whole, "without any picture they stay where they are");

  [project release];
  [stack release];
  [arp release];
  return 0;
}
