/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip+Edits.h"

#import "VEEffectCatalog.h"

#include <math.h>

const double VESlowestSpeed = 0.1;
const double VEFastestSpeed = 20.0;
const double VEShortestClip = 0.1;
const double VELongestStill = 3600.0;

/* The smallest that the effect can be. */
static const double kSmallestHidden = 0.01;

@implementation VEClip (Edits)

- (void)playAtSpeed:(double)speed keepsPitch:(NSNumber *)keepsPitch
{
  if (!(speed >= VESlowestSpeed && speed <= VEFastestSpeed))
    [NSException raise: NSInvalidArgumentException
                format: @"A clip cannot play at %g times its speed", speed];
  self.speed = speed;
  if (keepsPitch != nil)
    self.keepsPitch = [keepsPitch boolValue];
  [self.speedKeyframes removeAllObjects];
}

- (void)playAtVolume:(double)volume
{
  self.volume = volume;
  self.muted = NO;
  for (NSNumber *time in [self.volumeKeyframes keyTimes])
    [self.volumeKeyframes removeValueAtTime: [time doubleValue]];
}

- (void)rotateBy:(double)degrees
{
  double turned = fmod(self.rotationDegrees + degrees, 360.0);
  self.rotationDegrees = turned < 0.0 ? turned + 360.0 : turned;
}

- (double)boundaryForSourceTime:(double)time
{
  double rate = self.isFrozen || self.speed <= 0.0 ? 1.0 : self.speed;
  double played = self.isReversed && !self.isFrozen ? self.sourceOut - time
                                                    : time - self.sourceIn;
  return self.timelineStart + played / rate;
}

- (void)hidePartOfPicture:(NSRect)part
{
  VEEffect *effect = [VEEffectCatalog freshEffectWithID: @"mosaic"];
  [effect setNumber: NSMidX(part) forParameterNamed: @"center-x"];
  [effect setNumber: NSMidY(part) forParameterNamed: @"center-y"];
  [effect setNumber: MAX(kSmallestHidden, NSWidth(part))
    forParameterNamed: @"width"];
  [effect setNumber: MAX(kSmallestHidden, NSHeight(part))
    forParameterNamed: @"height"];
  [self.effects addObject: effect];
  [effect release];
}

@end
