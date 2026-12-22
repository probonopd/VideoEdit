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
#import <math.h>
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

  /* --- how a value travels from one key to the next --- */
  {
    VEKeyframes *kf = [[VEKeyframes new] autorelease];
    [kf setValue: 0.0 atTime: 0.0];
    [kf setValue: 1.0 atTime: 1.0];
    PASS([kf styleAtTime: 0.0] == VEKeyframeStyleLinear,
         "a key moves on in a straight line unless told otherwise");
    PASS(fabs([kf valueAtTime: 0.25] - 0.25) < 1e-9, "(%.3f at a quarter)",
         [kf valueAtTime: 0.25]);

    [kf setStyleForAllKeys: VEKeyframeStyleSmooth];
    double eased = [kf valueAtTime: 0.25];
    PASS(fabs(eased - (0.5 - 0.5 * cos(M_PI * 0.25))) < 1e-9,
         "a smooth key eases in and out (%.3f at a quarter)", eased);
    PASS(fabs([kf valueAtTime: 0.5] - 0.5) < 1e-9,
         "and passes the middle in the middle");

    [kf setStyleForAllKeys: VEKeyframeStyleHold];
    PASS([kf valueAtTime: 0.9] == 0.0,
         "a held key keeps its value until the next one (%.3f)",
         [kf valueAtTime: 0.9]);
    PASS([kf valueAtTime: 1.0] == 1.0, "and then jumps");

    VEKeyframes *back = [VEKeyframes keyframesWithSerializedRepresentation:
                           [kf serializedRepresentation]];
    PASS([back styleAtTime: 0.0] == VEKeyframeStyleHold,
         "how a key moves survives saving the project");
    [back release];

    /* Projects from before styles existed read as straight lines. */
    VEKeyframes *old = [VEKeyframes keyframesWithSerializedRepresentation:
      @[ @{ @"time": @0, @"value": @0 }, @{ @"time": @1, @"value": @1 } ]];
    PASS([old styleAtTime: 0.0] == VEKeyframeStyleLinear,
         "keys saved before styles existed move in a straight line");
    [old release];
  }

  /* --- the course counted from a later start, as after a split --- */
  for (VEKeyframeStyle style = VEKeyframeStyleLinear;
       style <= VEKeyframeStyleSmooth; style++)
    {
      VEKeyframes *whole = [[VEKeyframes new] autorelease];
      [whole setValue: 3.0 atTime: 0.0];
      [whole setValue: 1.0 atTime: 1.0];
      [whole setValue: 5.0 atTime: 3.0];
      [whole setStyleForAllKeys: style];
      VEKeyframes *later = [[whole copy] autorelease];
      [later moveStartTo: 1.7];
      double worst = 0.0;
      for (double t = 0.0; t < 2.0; t += 0.05)
        worst = MAX(worst, fabs([whole valueAtTime: 1.7 + t]
                                - [later valueAtTime: t]));
      PASS(worst < 1e-9, "style %d: the values stay the same (%g)",
           (int)style, worst);
      [later moveStartTo: 0.6];
      worst = 0.0;
      for (double t = 0.0; t < 1.4; t += 0.05)
        worst = MAX(worst, fabs([whole valueAtTime: 2.3 + t]
                                - [later valueAtTime: t]));
      PASS(worst < 1e-9, "style %d: and after another split (%g)",
           (int)style, worst);
      PASS([later count] == 2, "style %d: nothing else is kept (%d keys)",
           (int)style, (int)[later count]);
    }

  [arp release];
  return 0;
}
