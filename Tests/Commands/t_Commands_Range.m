/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Ripple Delete Range takes a piece out of all tracks and closes the gap,
 * Lift Range leaves it open. Either is one step, and undo and redo bring
 * back everything, subtitles and markers too. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VERemoveRangeCommand.h"
#import "VESubtitle.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VETrack.h"
#import "VETransitionModel.h"

static VEProject *project;

static VEClip *NewClip(NSString *name, double seconds)
{
  VEClip *clip = [[VEClip clipWithAssetID: name] autorelease];
  clip.uniqueID = name;
  clip.sourceOut = seconds;
  return clip;
}

static void Put(VETrackKind kind, VEClip *clip, double start)
{
  clip.timelineStart = start;
  [[project.timeline trackForKind: kind] addClip: clip];
}

static void AddMarker(double time)
{
  [project.timeline addMarker:
    [[VETimelineMarker markerWithTime: time label: @"M" color: nil]
      autorelease]];
}

/* Two pictures of 5 s and 5 s, music under both, titles before, in and
 * after, subtitles and markers. */
static void MakeFilm(void)
{
  [project release];
  project = [VEProject new];
  project.settings.fps = 25.0;
  [project.timeline appendClipsToMain:
    @[ NewClip(@"a", 5.0), NewClip(@"b", 5.0) ]];
  Put(VETrackKindMusic, NewClip(@"music", 10.0), 0.0);
  Put(VETrackKindTitles, NewClip(@"early", 1.0), 1.0);
  Put(VETrackKindTitles, NewClip(@"inside", 1.0), 4.5);
  Put(VETrackKindTitles, NewClip(@"late", 1.0), 8.0);
  [project setSubtitles: @[
    [VESubtitle subtitleWithStart: 1.0 end: 2.0 text: @"one"],
    [VESubtitle subtitleWithStart: 3.5 end: 7.0 text: @"two"],
    [VESubtitle subtitleWithStart: 4.5 end: 5.5 text: @"three"],
    [VESubtitle subtitleWithStart: 8.0 end: 9.0 text: @"four"] ]];
  AddMarker(2.0);
  AddMarker(4.0);
  AddMarker(5.0);
  AddMarker(9.0);
}

/* "a 0-4 (0-4), ..." of one track. */
static NSString *Clips(VETrackKind kind)
{
  NSMutableArray *list = [NSMutableArray array];
  NSArray *clips = [[project.timeline trackForKind: kind].clips
    sortedArrayUsingComparator: ^NSComparisonResult(VEClip *a, VEClip *b) {
      return [@(a.timelineStart) compare: @(b.timelineStart)]; }];
  for (VEClip *clip in clips)
    [list addObject: [NSString stringWithFormat: @"%@ %g-%g (%g-%g)",
      [clip isGap] ? @"gap" : clip.assetID, clip.timelineStart,
      clip.timelineEnd, clip.sourceIn, clip.sourceOut]];
  return [list componentsJoinedByString: @", "];
}

static NSString *Subtitles(void)
{
  NSMutableArray *list = [NSMutableArray array];
  for (VESubtitle *one in project.subtitles)
    [list addObject: [NSString stringWithFormat: @"%@ %g-%g", one.text,
                               one.startTime, one.endTime]];
  return [list componentsJoinedByString: @", "];
}

static NSString *Markers(void)
{
  NSMutableArray *list = [NSMutableArray array];
  for (VETimelineMarker *one in [project.timeline markersInTimeOrder])
    [list addObject: [NSString stringWithFormat: @"%g", one.time]];
  return [list componentsJoinedByString: @", "];
}

static NSDictionary *State(void)
{
  return [project plistRepresentation];
}

static BOOL Same(NSDictionary *a, NSDictionary *b)
{
  return [a[@"timeline"] isEqual: b[@"timeline"]]
    && [a[@"subtitles"] isEqual: b[@"subtitles"]];
}

static void Remove(double from, double to, BOOL closesGap, const char *what)
{
  NSDictionary *before = State();
  VERemoveRangeCommand *command =
    [[[VERemoveRangeCommand alloc] initWithProject: project from: from to: to
                                         closesGap: closesGap] autorelease];
  PASS([command isValid] && [command execute], "%s", what);
  NSDictionary *after = State();
  [command undo];
  PASS(Same(State(), before), "it is undone as one step");
  [command redo];
  PASS(Same(State(), after), "and redone");
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  MakeFilm();
  Remove(4.0, 6.0, YES, "two seconds over a cut are cut out");
  PASS_EQUAL(Clips(VETrackKindMain), @"a 0-4 (0-4), b 4-8 (1-5)",
             "the pictures close up");
  PASS_EQUAL(Clips(VETrackKindMusic), @"music 0-4 (0-4), music 4-8 (6-10)",
             "the music is cut where the pictures are");
  PASS_EQUAL(Clips(VETrackKindTitles), @"early 1-2 (0-1), late 6-7 (0-1)",
             "a title in it goes, one after it moves along");
  PASS_EQUAL(Subtitles(), @"one 1-2, two 3.5-5, four 6-7",
             "so do the subtitles; one that reaches over it gets shorter");
  PASS_EQUAL(Markers(), @"2, 4, 4, 7",
             "and the markers; one in the range goes to the cut");

  MakeFilm();
  Remove(4.0, 6.0, NO, "or are lifted out");
  PASS_EQUAL(Clips(VETrackKindMain),
             @"a 0-4 (0-4), gap 4-6 (0-2), b 6-10 (1-5)",
             "which leaves a gap in the storyline");
  PASS_EQUAL(Clips(VETrackKindMusic), @"music 0-4 (0-4), music 6-10 (6-10)",
             "and in the music");
  PASS_EQUAL(Clips(VETrackKindTitles), @"early 1-2 (0-1), late 8-9 (0-1)",
             "nothing moves");
  PASS_EQUAL(Subtitles(), @"one 1-2, two 3.5-4, two 6-7, four 8-9",
             "no subtitle stays in it");
  PASS_EQUAL(Markers(), @"2, 4, 5, 9", "the markers stay");

  /* The ends of the film. */
  MakeFilm();
  Remove(0.0, 5.0, YES, "the beginning of the film can go");
  PASS_EQUAL(Clips(VETrackKindMain), @"b 0-5 (0-5)", "a whole clip with it");
  PASS_EQUAL(Clips(VETrackKindMusic), @"music 0-5 (5-10)", "and its music");
  MakeFilm();
  Remove(0.0, 2.0, NO, "or be lifted");
  PASS_EQUAL(Clips(VETrackKindMain), @"gap 0-2 (0-2), a 2-5 (2-5), b 5-10 (0-5)",
             "the film then begins with the gap");
  MakeFilm();
  Remove(7.0, 60.0, NO, "the end of the film can be lifted");
  PASS_EQUAL(Clips(VETrackKindMain), @"a 0-5 (0-5), b 5-7 (0-2)",
             "after which nothing has to be kept in place");

  /* Inside one clip, which has an own beginning and end. */
  MakeFilm();
  VEClip *a = [project.timeline clipWithID: @"a"];
  a.fadeInSeconds = a.fadeOutSeconds = 0.5;
  Remove(1.0, 3.0, YES, "a piece in the middle of a clip");
  PASS_EQUAL(Clips(VETrackKindMain), @"a 0-1 (0-1), a 1-3 (3-5), b 3-8 (0-5)",
             "leaves both its parts");
  VEClip *part = project.timeline.mainTrack.clips[1];
  PASS(a.fadeInSeconds == 0.5 && a.fadeOutSeconds == 0.0
       && part.fadeInSeconds == 0.0 && part.fadeOutSeconds == 0.5,
       "the fades stay at the ends of the clip");
  MakeFilm();
  [project.timeline clipWithID: @"a"].speed = 2.0;
  [project.timeline clipWithID: @"b"].reversed = YES;
  [project.timeline packMainTrack];
  Remove(2.0, 3.5, YES, "a fast clip and one that plays backwards");
  PASS_EQUAL(Clips(VETrackKindMain), @"a 0-2 (0-4), b 2-6 (0-4)",
             "are cut at the right pictures");

  /* A dissolve of 2 s from 4 to 6 s: a 0-6, b 4-10. */
  for (int place = 0; place < 3; place++)
    {
      [project release];
      project = [VEProject new];
      project.settings.fps = 25.0;
      VEClip *left = NewClip(@"a", 6.0), *right = NewClip(@"b", 6.0);
      left.transitionOut = [[VETransitionModel transitionWithID: @"dissolve"
                                                durationSeconds: 2.0]
                             autorelease];
      [project.timeline appendClipsToMain: @[ left, right ]];
      [project.timeline packMainTrack];
      Put(VETrackKindMusic, NewClip(@"music", 10.0), 0.0);
      double from[] = { 5.0, 3.0, 4.5 }, to[] = { 7.0, 5.0, 5.5 };
      NSArray *pictures = @[ @"a 0-5 (0-5), b 5-8 (3-6)",
                             @"a 0-3 (0-3), b 3-8 (1-6)",
                             @"a 0-4.5 (0-4.5), b 4.5-9 (1.5-6)" ];
      NSArray *music = @[ @"music 0-5 (0-5), music 5-8 (7-10)",
                          @"music 0-3 (0-3), music 3-8 (5-10)",
                          @"music 0-4.5 (0-4.5), music 4.5-9 (5.5-10)" ];
      Remove(from[place], to[place], YES, "a cut in a transition");
      PASS_EQUAL(Clips(VETrackKindMain), pictures[place],
                 "ends it, and the film gets shorter by just the range");
      PASS_EQUAL(Clips(VETrackKindMusic), music[place], "like the music");
    }

  /* What cannot be done. */
  MakeFilm();
  PASS(![[[[VERemoveRangeCommand alloc] initWithProject: project from: 3.0
           to: 3.0 closesGap: YES] autorelease] isValid],
       "a range needs a length");
  PASS(![[[[VERemoveRangeCommand alloc] initWithProject: project from: 20.0
           to: 30.0 closesGap: YES] autorelease] isValid],
       "and something in it");
  VEClip *gap = [[VEClip gapWithDuration: 1.0] autorelease];
  NSMutableDictionary *payload = [[gap.titlePayload mutableCopy] autorelease];
  payload[VETitleTextKey] = @"The End";
  gap.titlePayload = payload;
  PASS(![gap isGap] && [gap isTitleClip],
       "a gap that is given a text is a title");

  [project release];
  [arp release];
  return 0;
}
