/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What a track does to its sound - its gain, where it sits between the
 * speakers, whether it is muted or soloed - is part of the project, so
 * changing it is an edit that can be undone. The clips on the track are
 * not touched by it. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VETrackStateCommand.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VETimeline *timeline = [VETimeline new];
  VETrack *music = [timeline trackForKind: VETrackKindMusic];
  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.sourceOut = 3.0;
  [music addClip: clip];
  [clip release];

  VETrackStateCommand *cmd =
    [[VETrackStateCommand alloc] initWithTimeline: timeline
                                          trackID: music.uniqueID
                                             name: @"Mix"
                                         mutation: ^(VETrack *track) {
                                           track.gain = 1.8;
                                           track.pan = -0.6;
                                           track.muted = YES;
                                         }];
  PASS([cmd execute], "the track is mixed");
  PASS(music.gain == 1.8 && music.pan == -0.6 && music.muted,
       "with what was asked for (%g, %g, %d)",
       music.gain, music.pan, (int)music.muted);
  PASS([music.clips count] == 1, "and its clips stay where they are");

  [cmd undo];
  PASS(music.gain == 1.0 && music.pan == 0.0 && !music.muted,
       "undo puts the mix back (%g, %g, %d)",
       music.gain, music.pan, (int)music.muted);
  PASS([music.clips count] == 1, "without touching the clips");

  [cmd redo];
  PASS(music.gain == 1.8 && music.muted, "and it can be done again");
  [cmd release];

  /* A track that is not there is refused rather than guessed at. */
  VETrackStateCommand *stranger =
    [[VETrackStateCommand alloc] initWithTimeline: timeline
                                          trackID: @"no-such-track"
                                             name: @"Mix"
                                         mutation: ^(VETrack *track) {
                                           track.gain = 0.0;
                                         }];
  PASS(![stranger execute], "a track that is not there is refused");
  [stranger release];

  [timeline release];
  [arp release];
  return 0;
}
