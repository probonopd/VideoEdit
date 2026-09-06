/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VEKeyframes: generic time->value track with
 * linear interpolation. Times are relative to clip start (the class itself
 * only deals in seconds). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../Model/VEKeyframes.h"

#define PASS_NEAR(v, want, desc) \
  do { double v_ = (v), w_ = (want); \
       PASS((v_ > w_ - 1e-9) && (v_ < w_ + 1e-9), \
            "%s (got %.9f want %.9f)", desc, v_, w_); } while (0)

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- empty track behaviour --- */
  {
    VEKeyframes *kf = [VEKeyframes new];
    PASS(kf.isEmpty == YES, "new keyframe track is empty");
    PASS_NEAR([kf valueAtTime: 5.0], 0.0, "value on empty track is 0");
    PASS(kf.count == 0, "count of empty track is zero");
    PASS_RUNS([kf removeValueAtTime: 3.0],
              "removing from empty track does not raise");
    PASS(kf.isEmpty == YES, "still empty after removing missing key");
  }

  /* --- exact keys --- */
  {
    VEKeyframes *kf = [VEKeyframes new];
    [kf setValue: 5.0 atTime: 10.0];
    PASS(kf.isEmpty == NO, "non-empty after first key");
    PASS(kf.count == 1, "count reflects one key");
    PASS_NEAR([kf valueAtTime: 10.0], 5.0, "exact key returns its value");
  }

  /* --- linear interpolation between keys --- */
  {
    VEKeyframes *kf = [VEKeyframes new];
    [kf setValue: 5.0 atTime: 10.0];
    [kf setValue: 7.0 atTime: 20.0];
    PASS(kf.count == 2, "two distinct times give two keys");
    PASS_NEAR([kf valueAtTime: 15.0], 6.0, "midpoint interpolates linearly");
    PASS_NEAR([kf valueAtTime: 12.5], 5.5, "quarter point interpolates");
    PASS_NEAR([kf valueAtTime: 17.5], 6.5, "three-quarter point interpolates");
    [kf setValue: 7.5 atTime: 20.0];
    PASS(kf.count == 2, "re-setting same time replaces instead of duplicating");
    PASS_NEAR([kf valueAtTime: 20.0], 7.5, "re-set key has the new value");
  }

  /* --- clamping outside the keyed range --- */
  {
    VEKeyframes *kf = [VEKeyframes new];
    [kf setValue: 5.0 atTime: 10.0];
    [kf setValue: 7.0 atTime: 20.0];
    PASS_NEAR([kf valueAtTime: 0.0], 5.0,
              "before first key clamps to first value");
    PASS_NEAR([kf valueAtTime: 30.0], 7.0,
              "after last key clamps to last value");
  }

  /* --- single key holds everywhere --- */
  {
    VEKeyframes *kf = [VEKeyframes new];
    [kf setValue: 3.25 atTime: 4.0];
    PASS_NEAR([kf valueAtTime: 100.0], 3.25, "single key holds after it");
    PASS_NEAR([kf valueAtTime: 0.0], 3.25, "single key holds before it");
  }

  /* --- removal --- */
  {
    VEKeyframes *kf = [VEKeyframes new];
    [kf setValue: 5.0 atTime: 10.0];
    [kf setValue: 7.0 atTime: 20.0];
    [kf removeValueAtTime: 10.0];
    PASS(kf.count == 1, "removed key disappears from count");
    PASS_NEAR([kf valueAtTime: 15.0], 7.0,
              "interpolation falls back to remaining single key");
    [kf removeValueAtTime: 20.0];
    PASS(kf.isEmpty == YES, "removing all keys empties the track");
  }

  /* --- serialization round trip --- */
  {
    VEKeyframes *kf = [VEKeyframes new];
    [kf setValue: 1.5 atTime: 2.0];
    [kf setValue: 9.75 atTime: 8.0];
    NSArray *ser = [kf serializedRepresentation];
    PASS(ser != nil, "keyframes serialize to a plist object");
    VEKeyframes *copy = [VEKeyframes keyframesWithSerializedRepresentation: ser];
    PASS(copy.count == 2, "round trip keeps key count");
    PASS_NEAR([copy valueAtTime: 2.0], 1.5, "round trip keeps first key");
    PASS_NEAR([copy valueAtTime: 8.0], 9.75, "round trip keeps second key");
    PASS_NEAR([copy valueAtTime: 5.0], 5.625,
              "round trip keeps interpolated midpoint");
  }

  [arp release];
  return 0;
}
