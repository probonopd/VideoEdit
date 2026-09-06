/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VEKeyframeAnimation: manages keyframes for a
 * single property with keyframe mode state (SPEC 24). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../Model/VEKeyframeAnimation.h"

#define PASS_NEAR(v, want, desc) \
  do { double v_ = (v), w_ = (want); \
       PASS((v_ > w_ - 1e-9) && (v_ < w_ + 1e-9), \
            "%s (got %.9f want %.9f)", desc, v_, w_); } while (0)

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- creation and property name --- */
  {
    VEKeyframeAnimation *anim = [[VEKeyframeAnimation alloc] initWithPropertyName: @"volume"];
    PASS([[anim propertyName] isEqualToString: @"volume"], "property name preserved");
    PASS(anim.keyframeModeEnabled == NO, "keyframe mode starts disabled");
    PASS(anim.hasKeyframes == NO, "no keyframes initially");
    [anim release];
  }

  /* --- add keyframes --- */
  {
    VEKeyframeAnimation *anim = [[VEKeyframeAnimation alloc] initWithPropertyName: @"opacity"];
    [anim addKeyframeAtTime: 1.0 value: 0.5];
    PASS(anim.hasKeyframes == YES, "has keyframes after adding one");
    PASS(anim.count == 1, "count is 1 after add");
    PASS_NEAR([anim valueAtTime: 1.0], 0.5, "value at key time is correct");

    [anim addKeyframeAtTime: 2.0 value: 0.8];
    PASS(anim.count == 2, "count is 2 after second add");

    [anim addKeyframeAtTime: 1.0 value: 0.9];
    PASS(anim.count == 2, "replacing same time does not increase count");
    PASS_NEAR([anim valueAtTime: 1.0], 0.9, "value was replaced");
    [anim release];
  }

  /* --- remove keyframes --- */
  {
    VEKeyframeAnimation *anim = [[VEKeyframeAnimation alloc] initWithPropertyName: @"scale"];
    [anim addKeyframeAtTime: 0.0 value: 1.0];
    [anim addKeyframeAtTime: 5.0 value: 2.0];
    PASS(anim.count == 2, "two keyframes added");

    [anim removeKeyframeAtTime: 0.0];
    PASS(anim.count == 1, "one keyframe removed");
    PASS(anim.hasKeyframes == YES, "still has keyframes");

    [anim removeKeyframeAtTime: 5.0];
    PASS(anim.hasKeyframes == NO, "no keyframes after removing all");

    [anim removeKeyframeAtTime: 999.0];
    PASS(anim.count == 0, "removing nonexistent keyframe is no-op");
    [anim release];
  }

  /* --- timesSorted --- */
  {
    VEKeyframeAnimation *anim = [[VEKeyframeAnimation alloc] initWithPropertyName: @"rotation"];
    [anim addKeyframeAtTime: 3.0 value: 45.0];
    [anim addKeyframeAtTime: 1.0 value: 10.0];
    [anim addKeyframeAtTime: 5.0 value: 90.0];

    NSArray<NSNumber *> *times = anim.timesSorted;
    PASS(times.count == 3, "timesSorted returns all times");
    PASS_NEAR(times[0].doubleValue, 1.0, "first time is smallest");
    PASS_NEAR(times[1].doubleValue, 3.0, "middle time is correct");
    PASS_NEAR(times[2].doubleValue, 5.0, "last time is largest");
    [anim release];
  }

  /* --- valueAtTime interpolation --- */
  {
    VEKeyframeAnimation *anim = [[VEKeyframeAnimation alloc] initWithPropertyName: @"volume"];
    [anim addKeyframeAtTime: 0.0 value: 0.0];
    [anim addKeyframeAtTime: 4.0 value: 1.0];
    PASS_NEAR([anim valueAtTime: 0.0], 0.0, "value at first key");
    PASS_NEAR([anim valueAtTime: 2.0], 0.5, "midpoint interpolates");
    PASS_NEAR([anim valueAtTime: 4.0], 1.0, "value at last key");
    PASS_NEAR([anim valueAtTime: -1.0], 0.0, "before first key clamps");
    PASS_NEAR([anim valueAtTime: 10.0], 1.0, "after last key clamps");
    [anim release];
  }

  /* --- keyframe mode toggle --- */
  {
    VEKeyframeAnimation *anim = [[VEKeyframeAnimation alloc] initWithPropertyName: @"opacity"];
    PASS(anim.keyframeModeEnabled == NO, "starts disabled");
    anim.keyframeModeEnabled = YES;
    PASS(anim.keyframeModeEnabled == YES, "can be enabled");
    anim.keyframeModeEnabled = NO;
    PASS(anim.keyframeModeEnabled == NO, "can be disabled again");
    [anim release];
  }

  /* --- clearAllKeyframes --- */
  {
    VEKeyframeAnimation *anim = [[VEKeyframeAnimation alloc] initWithPropertyName: @"positionX"];
    [anim addKeyframeAtTime: 0.0 value: 10.0];
    [anim addKeyframeAtTime: 1.0 value: 20.0];
    [anim addKeyframeAtTime: 2.0 value: 30.0];
    PASS(anim.hasKeyframes == YES, "has keyframes before clear");
    [anim clearAllKeyframes];
    PASS(anim.hasKeyframes == NO, "no keyframes after clear");
    PASS(anim.count == 0, "count is zero after clear");
    [anim release];
  }

  /* --- serialization round trip --- */
  {
    VEKeyframeAnimation *anim = [[VEKeyframeAnimation alloc] initWithPropertyName: @"scale"];
    [anim addKeyframeAtTime: 0.5 value: 1.0];
    [anim addKeyframeAtTime: 3.0 value: 1.5];
    anim.keyframeModeEnabled = YES;

    NSArray *ser = [anim serializedRepresentation];
    PASS(ser != nil, "serializes to plist");
    VEKeyframeAnimation *copy = [VEKeyframeAnimation animationWithSerializedRepresentation: ser propertyName: @"scale"];
    PASS(copy.count == 2, "round trip preserves count");
    PASS_NEAR([copy valueAtTime: 0.5], 1.0, "round trip preserves first key");
    PASS_NEAR([copy valueAtTime: 3.0], 1.5, "round trip preserves second key");
    [anim release];
    [copy release];
  }

  [arp release];
  return 0;
}
