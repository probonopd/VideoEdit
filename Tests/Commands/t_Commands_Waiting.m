/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Waiting is cut out of a recording, or played quickly, on all tracks at
 * once and in one undo step. */

#import <Foundation/Foundation.h>
#include <math.h>
#import "Testing.h"
#import "VEClip.h"
#import "VEClip+Zoom.h"
#import "VEKeyframes.h"
#import "VEShortenWaitingCommand.h"
#import "VETimeline.h"
#import "VETrack.h"

static VETimeline *timeline;

static NSString *Places(VETrackKind kind)
{
  NSMutableArray *parts = [NSMutableArray array];
  for (VEClip *clip in [timeline trackForKind: kind].clips)
    [parts addObject: [NSString stringWithFormat: @"%g-%g(%g)",
      round(clip.timelineStart * 1000.0) / 1000.0,
      round(clip.timelineEnd * 1000.0) / 1000.0,
      round(clip.sourceIn * 1000.0) / 1000.0]];
  return [parts componentsJoinedByString: @" "];
}

static VEClip *Clip(NSString *asset, double start, double length)
{
  VEClip *clip = [[VEClip clipWithAssetID: asset] autorelease];
  clip.sourceOut = length;
  clip.timelineStart = start;
  return clip;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  timeline = [VETimeline new];
  VEClip *first = Clip(@"other", 0.0, 5.0);
  VEClip *recording = Clip(@"recording", 0.0, 20.0);
  VEClip *last = Clip(@"end", 0.0, 5.0);
  [timeline appendClipsToMain: @[ first, recording, last ]];
  VEClip *voice = Clip(@"voice", 5.0, 20.0);
  [[timeline trackForKind: VETrackKindMusic] addClip: voice];
  VEClip *title = [[VEClip titleClipWithText: @"X" durationSeconds: 2.0]
                    autorelease];
  title.timelineStart = 26.0;
  [[timeline trackForKind: VETrackKindTitles] addClip: title];
  [recording zoomToArea: NSMakeRect(0, 0, 0.5, 0.5) atTime: 14.0
             forSeconds: 5.0 frameSize: NSMakeSize(100, 100)];
  NSArray *ranges = @[ @[ @7.0, @9.0 ], @[ @15.0, @19.0 ] ];

  VEShortenWaitingCommand *cut = [[[VEShortenWaitingCommand alloc]
    initWithTimeline: timeline clipID: recording.uniqueID
            soundIDs: @[ voice.uniqueID ] ranges: ranges speed: 0.0]
    autorelease];
  PASS([cut execute], "waiting is cut");
  PASS_EQUAL(Places(VETrackKindMain),
             @"0-5(0) 5-7(0) 7-13(4) 13-19(14) 19-24(0)", "out of the picture");
  PASS_EQUAL(Places(VETrackKindMusic), @"5-7(0) 7-13(4) 13-19(14)",
             "and out of the sound");
  PASS_EQUAL(Places(VETrackKindTitles), @"20-22(0)",
             "what comes later stays with its picture");
  [cut undo];
  PASS_EQUAL(Places(VETrackKindMain), @"0-5(0) 5-25(0) 25-30(0)",
             "one undo brings it back");
  PASS_EQUAL(Places(VETrackKindMusic), @"5-25(0)", "with the sound");
  [cut redo];
  PASS_EQUAL(Places(VETrackKindTitles), @"20-22(0)", "and redo cuts again");
  [cut undo];

  VEShortenWaitingCommand *quick = [[[VEShortenWaitingCommand alloc]
    initWithTimeline: timeline clipID: recording.uniqueID
            soundIDs: @[ voice.uniqueID ] ranges: ranges speed: 8.0]
    autorelease];
  PASS([quick execute], "waiting passes quickly");
  PASS_EQUAL(Places(VETrackKindMain), @"0-5(0) 5-7(0) 7-7.25(2) 7.25-13.25(4) "
             @"13.25-13.75(10) 13.75-19.75(14) 19.75-24.75(0)",
             "eight times as fast");
  PASS_EQUAL(Places(VETrackKindMusic),
             @"5-7(0) 7.25-13.25(4) 13.75-19.75(14)", "and silently");
  PASS([timeline trackForKind: VETrackKindMain].clips[2].muted
       && !recording.muted, "the picture that passes quickly is silent, too");
  VEClip *part = [timeline trackForKind: VETrackKindMain].clips[4];
  PASS(fabs([part.scaleKeyframes valueAtTime: 0.0] - 2.0) < 1e-6
       && fabs([part.scaleKeyframes valueAtTime: 0.5] - 2.0) < 1e-6,
       "a zoom goes on through it");
  [quick undo];
  PASS(fabs([recording.scaleKeyframes valueAtTime: 12.0] - 2.0) < 1e-6,
       "and is as it was after the undo");

  VEShortenWaitingCommand *nothing = [[[VEShortenWaitingCommand alloc]
    initWithTimeline: timeline clipID: recording.uniqueID soundIDs: @[]
              ranges: @[ @[ @30.0, @31.0 ] ] speed: 0.0] autorelease];
  PASS(![nothing execute], "nothing to cut is nothing done");
  [arp release];
  return 0;
}
