/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Keystroke captions stay with the moment of the recording at which the
 * keys were pressed, whatever is done to the picture, and every edit can
 * be undone and done again. */

#import <Foundation/Foundation.h>
#include <math.h>
#import "Testing.h"
#import "VEClip.h"
#import "VEClip+Keystrokes.h"
#import "VEClipStateCommand.h"
#import "VEEditingCommands.h"
#import "VETimeline.h"
#import "VETitleTemplate.h"
#import "VETrack.h"

static VETimeline *timeline;
static VEClip *picture;
static VETrack *captions;

static void AddCaption(double start)
{
  VEClip *clip = [VEClip titleClipWithText: @"X" durationSeconds: 1.5];
  NSMutableDictionary *payload =
    [NSMutableDictionary dictionaryWithDictionary: clip.titlePayload];
  payload[VETitleRoleKey] = VETitleRoleKeystroke;
  clip.titlePayload = payload;
  clip.timelineStart = start;
  [captions addClip: clip];
  [clip release];
}

/* A recording of 10 s after another clip of 5 s, with captions at 2, 4 and
 * 8 seconds of the recording. */
static void Fresh(void)
{
  [timeline release];
  timeline = [VETimeline new];
  VEClip *first = [VEClip clipWithAssetID: @"other"];
  first.sourceOut = 5.0;
  picture = [VEClip clipWithAssetID: @"recording"];
  picture.sourceOut = 10.0;
  [timeline appendClipsToMain: @[ first, picture ]];
  [first release];
  [picture release];
  captions = [timeline addTrackOfKind: VETrackKindTitles
                            mediaType: VETrackMediaTypeVideo];
  AddCaption(7.0);
  AddCaption(9.0);
  AddCaption(13.0);
}

static NSString *Places(void)
{
  NSMutableArray *parts = [NSMutableArray array];
  for (VEClip *clip in captions.clips)
    [parts addObject: [NSString stringWithFormat: @"%g-%g",
      round(clip.timelineStart * 1000.0) / 1000.0,
      round(clip.timelineEnd * 1000.0) / 1000.0]];
  return [parts componentsJoinedByString: @" "];
}

static void Check(VECommand *command, NSString *expected, const char *what)
{
  NSString *before = Places();
  BOOL done = [command execute];
  NSString *after = Places();
  [command undo];
  NSString *undone = Places();
  [command redo];
  NSString *redone = Places();
  [command undo];
  NSString *again = Places();
  PASS(done && [after isEqualToString: expected], "%s (%s)", what,
       [after UTF8String]);
  PASS([undone isEqualToString: before] && [redone isEqualToString: expected]
       && [again isEqualToString: before],
       "undo and redo are exact (%s, %s, %s)", [undone UTF8String],
       [redone UTF8String], [again UTF8String]);
}

static VECommand *State(void (^mutation)(VEClip *))
{
  return [[[VEClipStateCommand alloc] initWithTimeline: timeline
    clipID: picture.uniqueID name: @"Edit" mutation: mutation] autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  Fresh();
  Check([[[VETrimClipCommand alloc] initWithTimeline: timeline
           clipID: picture.uniqueID edge: VETrimEdgeLeft
           toBoundaryTime: 8.0] autorelease],
        @"6-7.5 10-11.5",
        "what is trimmed off at the start takes its caption along");

  Fresh();
  Check([[[VETrimClipCommand alloc] initWithTimeline: timeline
           clipID: picture.uniqueID edge: VETrimEdgeRight
           toBoundaryTime: 12.0] autorelease],
        @"7-8.5 9-10.5", "and so does what is trimmed off at the end");

  Fresh();
  Check(State(^(VEClip *clip) { clip.speed = 2.0; }),
        @"6-7 7-8.5 9-10.5",
        "a faster picture brings them closer, none lies over the next");

  Fresh();
  Check(State(^(VEClip *clip) { clip.speed = 0.5; }),
        @"9-10.5 13-14.5 21-22.5", "a slower one takes them apart");

  Fresh();
  Check(State(^(VEClip *clip) { clip.reversed = YES; }),
        @"7-8.5 11-12.5 13-14.5", "backwards they come the other way round");

  Fresh();
  Check([[[VERippleDeleteCommand alloc] initWithTimeline: timeline
           clipID: [timeline.mainTrack.clips[0] uniqueID]] autorelease],
        @"2-3.5 4-5.5 8-9.5", "they follow a picture that moves");

  Fresh();
  Check([[[VERippleDeleteCommand alloc] initWithTimeline: timeline
           clipID: picture.uniqueID] autorelease],
        @"", "and go with one that is deleted");

  /* Cut out the middle: the piece behind has the last caption. */
  Fresh();
  [[[[VESplitClipCommand alloc] initWithTimeline: timeline
     clipID: picture.uniqueID atTime: 8.8] autorelease] execute];
  PASS_EQUAL(Places(), @"7-8.5 9-10.5 13-14.5", "a cut alone moves nothing");
  VEClip *middle = timeline.mainTrack.clips[2];
  [[[[VESplitClipCommand alloc] initWithTimeline: timeline
     clipID: middle.uniqueID atTime: 11.8] autorelease] execute];
  Check([[[VERippleDeleteCommand alloc] initWithTimeline: timeline
           clipID: middle.uniqueID] autorelease],
        @"7-8.5 10-11.5", "a middle that is cut out takes its caption along");

  /* By hand it can be anywhere. */
  Fresh();
  VEClip *caption = captions.clips[0];
  Check([[[VEMoveClipCommand alloc] initWithTimeline: timeline
           clipID: caption.uniqueID toTrackWithID: captions.uniqueID
           atTime: 7.3] autorelease],
        @"7.3-8.8 9-10.5 13-14.5", "a caption can be moved by hand");

  [timeline release];
  [arp release];
  return 0;
}
