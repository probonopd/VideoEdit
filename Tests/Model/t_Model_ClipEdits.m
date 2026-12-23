/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What is done to one clip, whoever asks for it. */

#import <Foundation/Foundation.h>
#include <math.h>
#import "Testing.h"
#import "VEClip+Edits.h"
#import "VESpeedKeyframe.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  VEClip *clip = [[VEClip clipWithAssetID: @"film"] autorelease];
  clip.sourceIn = 2.0;
  clip.sourceOut = 10.0;
  clip.timelineStart = 5.0;
  [clip.speedKeyframes addObject:
    [VESpeedKeyframe keyframeWithTime: 0.0 speed: 3.0]];
  [clip playAtSpeed: 2.0 keepsPitch: nil];
  PASS(clip.speed == 2.0 && clip.keepsPitch
       && [clip.speedKeyframes count] == 0, "one speed for the whole clip");
  [clip playAtSpeed: 2.0 keepsPitch: @NO];
  PASS(!clip.keepsPitch, "with the pitch of a tape");
  PASS_EXCEPTION([clip playAtSpeed: 21.0 keepsPitch: nil],
                 NSInvalidArgumentException, "no speed out of range");

  PASS([clip boundaryForSourceTime: 4.0] == 6.0
       && [clip boundaryForSourceTime: 0.0] == 4.0,
       "where a moment of the media is in the film");
  clip.reversed = YES;
  PASS([clip boundaryForSourceTime: 4.0] == 8.0, "and played backwards");

  clip.muted = YES;
  [clip.volumeKeyframes setValue: 0.2 atTime: 1.0];
  [clip playAtVolume: 1.5];
  PASS(clip.volume == 1.5 && !clip.muted && clip.volumeKeyframes.isEmpty,
       "one volume for the whole clip");

  [clip rotateBy: 270.0];
  [clip rotateBy: 180.0];
  PASS(clip.rotationDegrees == 90.0, "turned once around");
  [clip rotateBy: -180.0];
  PASS(clip.rotationDegrees == 270.0, "and back");

  [clip hidePartOfPicture: NSMakeRect(0.2, 0.4, 0.2, 0.001)];
  VEEffect *mosaic = clip.effects[0];
  PASS(fabs([mosaic valueForParameterNamed: @"center-x"] - 0.3) < 1e-9
       && fabs([mosaic valueForParameterNamed: @"width"] - 0.2) < 1e-9
       && [mosaic valueForParameterNamed: @"height"] == 0.01,
       "a part of the picture is made unreadable");
  [arp release];
  return 0;
}
