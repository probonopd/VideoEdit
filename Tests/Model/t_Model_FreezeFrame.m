/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A freeze frame holds one picture of a clip for as long as it lasts: the
 * frame the film shows at the moment it was made, whatever the clip's
 * speed or direction, and without sound. It is a clip of its own. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEClip.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.timelineStart = 10;
  clip.sourceIn = 2;
  clip.sourceOut = 8;
  clip.speed = 2;

  VEClip *still = [clip freezeFrameClipAtTimelineTime: 11 duration: 3];
  PASS(still != nil && [still isFrozen], "a freeze frame is a frozen clip");
  PASS_EQUAL(still.assetID, @"asset", "of the same media");
  PASS(![still.uniqueID isEqualToString: clip.uniqueID], "but a clip of its own");
  PASS(still.sourceIn == 4,
       "holding the frame the film shows then, at the clip's speed (%g)",
       still.sourceIn);
  PASS(still.timelineDuration == 3 && still.speed == 1,
       "for as long as asked, not scaled by a speed");
  PASS(still.muted, "and silent");
  PASS(![clip isFrozen], "the clip it came from is unchanged");

  still.speed = 2;
  PASS(still.timelineDuration == 3, "a frozen clip's length ignores speed");

  VEClip *backwards = [VEClip clipWithAssetID: @"asset"];
  backwards.timelineStart = 10;
  backwards.sourceIn = 2;
  backwards.sourceOut = 8;
  backwards.reversed = YES;
  VEClip *backStill = [backwards freezeFrameClipAtTimelineTime: 11 duration: 2];
  PASS(backStill.sourceIn == 7 && ![backStill isReversed],
       "a reversed clip freezes the frame it plays then (%g)",
       backStill.sourceIn);

  VEClip *loaded = [VEClip clipWithSerializedRepresentation:
                      [still serializedRepresentation]];
  PASS([loaded isFrozen], "a freeze frame is saved and loaded");
  VEClip *copied = [[still copy] autorelease];
  PASS([copied isFrozen], "and copied");
  PASS(![[VEClip clipWithSerializedRepresentation:
           [clip serializedRepresentation]] isFrozen],
       "an ordinary clip stays ordinary");

  [arp release];
  return 0;
}
