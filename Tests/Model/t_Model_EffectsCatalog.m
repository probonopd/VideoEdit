/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VEEffectCatalog and VEEffect: curated
 * definitions exist with sane parameter ranges, and the catalog hands out
 * fresh independent instances pre-filled with defaults. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../Model/VEEffect.h"
#import "../../Model/VEEffectCatalog.h"

static NSArray<NSString *> *requiredEffectIDs(void)
{
  return @[ @"brightness", @"contrast", @"saturation",
            @"blur", @"crop", @"resize", @"opacity" ];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- catalog contains every required effect --- */
  {
    for (NSString *effectID in requiredEffectIDs())
      {
        VEEffectDefinition *def =
          [VEEffectCatalog definitionForEffectID: effectID];
        PASS(def != nil, "catalog defines '%s'",
             effectID.UTF8String);
        PASS([def.effectID isEqual: effectID], "'%s' keeps its id",
             effectID.UTF8String);
        PASS([def.label length] > 0, "'%s' has a human label",
             effectID.UTF8String);
        PASS([def.parameters count] >= 1,
             "'%s' exposes at least one parameter", effectID.UTF8String);

        for (VEEffectParameterSpec *p in def.parameters)
          {
            PASS([p.name length] > 0,
                 "%s parameter name non-empty", effectID.UTF8String);
            PASS(p.minimumValue <= p.defaultValue
                 && p.defaultValue <= p.maximumValue,
                 "%s/%s respects min <= default <= max",
                 effectID.UTF8String, p.name.UTF8String);
          }
      }

    PASS([VEEffectCatalog allEffects].count >= requiredEffectIDs().count,
         "catalog lists at least the required effects");
    PASS([VEEffectCatalog containsEffectWithID: @"brightness"] == YES,
         "containsEffectWithID finds brightness");
    PASS([VEEffectCatalog containsEffectWithID: @"nonexistent"] == NO,
         "containsEffectWithID rejects unknown ids");
    PASS([VEEffectCatalog definitionForEffectID: @"nonexistent"] == nil,
         "definition lookup returns nil for unknown id");
    PASS([VEEffectCatalog humanLabelForEffectID: @"brightness"] != nil,
         "human label accessor works");
  }

  /* --- fresh effects carry defaults --- */
  {
    VEEffect *e = [VEEffectCatalog freshEffectWithID: @"brightness"];
    PASS(e != nil, "freshEffectWithID returns an instance");
    PASS([e.effectID isEqual: @"brightness"], "fresh effect keeps its id");

    NSDictionary *params = e.params;
    BOOL hasLevel = params[@"level"] != nil;
    PASS(hasLevel, "brightness fresh effect has 'level' parameter");
    PASS(EQ([params[@"level"] doubleValue], 1.0),
         "brightness level defaults to neutral 1.0");

    for (VEEffectDefinition *def in
           @[[VEEffectCatalog definitionForEffectID: @"contrast"],
             [VEEffectCatalog definitionForEffectID: @"saturation"],
             [VEEffectCatalog definitionForEffectID: @"blur"],
             [VEEffectCatalog definitionForEffectID: @"crop"],
             [VEEffectCatalog definitionForEffectID: @"resize"],
             [VEEffectCatalog definitionForEffectID: @"opacity"]])
      {
        VEEffect *fresh = [VEEffectCatalog freshEffectWithID: def.effectID];
        BOOL allDefaults = YES;
        for (VEEffectParameterSpec *p in def.parameters)
          {
            NSNumber *got = fresh.params[p.name];
            if (got == nil || !EQ([got doubleValue], p.defaultValue))
              allDefaults = NO;
          }
        PASS(allDefaults, "%s fresh instance carries every default",
             def.effectID.UTF8String);
      }
  }

  /* --- unknown ids yield nothing --- */
  {
    PASS([VEEffectCatalog freshEffectWithID: @"bogus"] == nil,
         "freshEffectWithID returns nil for unknown id");
  }

  /* --- fresh instances are independent of each other --- */
  {
    VEEffect *a = [VEEffectCatalog freshEffectWithID: @"opacity"];
    VEEffect *b = [VEEffectCatalog freshEffectWithID: @"opacity"];
    NSMutableDictionary *mut = [a.params mutableCopy];
    mut[@"opacity"] = @0.25;
    a.params = mut;
    PASS(![b.params[@"opacity"] isEqual: a.params[@"opacity"]],
         "mutating one fresh effect leaves another untouched");
  }

  /* --- effect serialization round trip --- */
  {
    VEEffect *e = [VEEffectCatalog freshEffectWithID: @"brightness"];
    NSMutableDictionary *mut = [e.params mutableCopy];
    mut[@"level"] = @1.75;
    e.params = mut;
    NSDictionary *ser = [e serializedRepresentation];
    VEEffect *back = [VEEffect effectWithSerializedRepresentation: ser];
    PASS([back.effectID isEqual: @"brightness"],
         "effect id survives serialization");
    PASS(EQ([back.params[@"level"] doubleValue], 1.75),
         "modified param survives serialization");
  }

  [arp release];
  return 0;
}
