/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VEDuckingEffect: defaults, property
 * access, serialization round-trip, copy independence, equality. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../Model/VEDuckingEffect.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- defaults --- */
  {
    VEDuckingEffect *e = [VEDuckingEffect duckingEffect];
    PASS(e != nil, "duckingEffect factory returns non-nil");
    PASS(e.isEnabled == NO, "enabled defaults to NO");
    PASS(EQ(e.reduction, 0.5), "reduction defaults to 0.5");
    PASS(EQ(e.transitionDuration, 0.3), "transitionDuration defaults to 0.3");
  }

  /* --- property access --- */
  {
    VEDuckingEffect *e = [VEDuckingEffect duckingEffect];
    e.enabled = YES;
    PASS(e.isEnabled == YES, "enabled can be set to YES");
    e.enabled = NO;
    PASS(e.isEnabled == NO, "enabled can be set to NO");

    e.reduction = 0.75;
    PASS(EQ(e.reduction, 0.75), "reduction can be set and read");
    e.reduction = 0.0;
    PASS(EQ(e.reduction, 0.0), "reduction can be set to 0 (full reduction)");

    e.transitionDuration = 1.5;
    PASS(EQ(e.transitionDuration, 1.5), "transitionDuration can be set and read");
    e.transitionDuration = 0.1;
    PASS(EQ(e.transitionDuration, 0.1), "transitionDuration can be set to minimum");
  }

  /* --- initWithReduction --- */
  {
    VEDuckingEffect *e = [[VEDuckingEffect alloc] initWithReduction: 0.8
                                                 transitionDuration: 1.0];
    PASS(e.isEnabled == YES, "initWithReduction enables the effect");
    PASS(EQ(e.reduction, 0.8), "initWithReduction sets reduction");
    PASS(EQ(e.transitionDuration, 1.0), "initWithReduction sets transitionDuration");
    [e release];
  }

  /* --- serialization round trip --- */
  {
    VEDuckingEffect *orig = [[VEDuckingEffect alloc] init];
    orig.enabled = YES;
    orig.reduction = 0.6;
    orig.transitionDuration = 0.5;

    NSDictionary *ser = [orig serializedRepresentation];
    VEDuckingEffect *back = [VEDuckingEffect duckingEffectWithSerializedRepresentation: ser];

    PASS(back != nil, "deserialized ducking effect is non-nil");
    PASS(back.isEnabled == YES, "enabled survives round trip");
    PASS(EQ(back.reduction, 0.6), "reduction survives round trip");
    PASS(EQ(back.transitionDuration, 0.5), "transitionDuration survives round trip");
    [orig release];
  }

  /* --- disabled ducking round trip --- */
  {
    VEDuckingEffect *orig = [VEDuckingEffect duckingEffect];
    orig.enabled = NO;
    orig.reduction = 0.9;
    orig.transitionDuration = 2.0;

    NSDictionary *ser = [orig serializedRepresentation];
    VEDuckingEffect *back = [VEDuckingEffect duckingEffectWithSerializedRepresentation: ser];

    PASS(back != nil, "deserialized disabled ducking is non-nil");
    PASS(back.isEnabled == NO, "disabled state survives round trip");
    PASS(EQ(back.reduction, 0.9), "reduction survives even when disabled");
    PASS(EQ(back.transitionDuration, 2.0), "transitionDuration survives even when disabled");
  }

  /* --- nil deserialization returns nil --- */
  {
    VEDuckingEffect *e = [VEDuckingEffect duckingEffectWithSerializedRepresentation: nil];
    PASS(e == nil, "nil dict returns nil");
  }

  /* --- empty dict deserialization --- */
  {
    VEDuckingEffect *e = [VEDuckingEffect duckingEffectWithSerializedRepresentation: @{}];
    PASS(e != nil, "empty dict returns non-nil");
    PASS(e.isEnabled == NO, "enabled defaults to NO from empty dict");
    PASS(EQ(e.reduction, 0.5), "reduction defaults to 0.5 from empty dict");
    PASS(EQ(e.transitionDuration, 0.3), "transitionDuration defaults to 0.3 from empty dict");
  }

  /* --- copy independence --- */
  {
    VEDuckingEffect *orig = [VEDuckingEffect duckingEffect];
    orig.enabled = YES;
    orig.reduction = 0.7;
    orig.transitionDuration = 1.2;

    VEDuckingEffect *copy = [orig copy];
    PASS(copy != orig, "copy is a different object");
    PASS(copy.isEnabled == orig.isEnabled, "copy has same enabled");
    PASS(EQ(copy.reduction, orig.reduction), "copy has same reduction");
    PASS(EQ(copy.transitionDuration, orig.transitionDuration), "copy has same transitionDuration");

    copy.reduction = 0.3;
    PASS(EQ(orig.reduction, 0.7), "mutating copy does not affect original");
    [copy release];
  }

  /* --- equality --- */
  {
    VEDuckingEffect *a = [VEDuckingEffect duckingEffect];
    a.enabled = YES;
    a.reduction = 0.5;
    a.transitionDuration = 0.3;

    VEDuckingEffect *b = [VEDuckingEffect duckingEffect];
    b.enabled = YES;
    b.reduction = 0.5;
    b.transitionDuration = 0.3;

    VEDuckingEffect *c = [VEDuckingEffect duckingEffect];
    c.enabled = NO;
    c.reduction = 0.5;
    c.transitionDuration = 0.3;

    PASS([a isEqual: b], "identical ducking effects are equal");
    PASS([a isEqual: c] == NO, "different enabled makes effects unequal");
    PASS([a isEqual: nil] == NO, "nil is not equal");
  }

  /* --- hash consistency with equality --- */
  {
    VEDuckingEffect *a = [VEDuckingEffect duckingEffect];
    a.enabled = YES;
    a.reduction = 0.5;
    a.transitionDuration = 0.3;

    VEDuckingEffect *b = [VEDuckingEffect duckingEffect];
    b.enabled = YES;
    b.reduction = 0.5;
    b.transitionDuration = 0.3;

    PASS([a hash] == [b hash], "equal objects have equal hashes");
  }

  [arp release];
  return 0;
}
