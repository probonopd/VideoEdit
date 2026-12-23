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
  /* The effects SPEC 17 asks for. */
  return @[ @"brightness", @"contrast", @"saturation", @"grade", @"mask", @"mosaic",
            @"temperature",
            @"exposure", @"blur", @"crop", @"resize", @"opacity",
            @"sharpen" ];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- the catalog outlives the event that asked for it first --- */
  {
    NSAutoreleasePool *event = [NSAutoreleasePool new];
    [VEEffectCatalog allEffects];
    [VEEffectCatalog allPresets];
    [event release];
    PASS([[VEEffectCatalog allEffects] count] > 0
         && [[VEEffectCatalog allPresets] count] > 0,
         "the catalog is still there for the next event");
  }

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

  /* --- effects have categories --- */
  {
    VEEffectDefinition *def = [VEEffectCatalog definitionForEffectID: @"brightness"];
    PASS(def.category == VEEffectCategoryColor,
         "brightness is in Color category");
    def = [VEEffectCatalog definitionForEffectID: @"blur"];
    PASS(def.category == VEEffectCategoryBlur,
         "blur is in Blur category");
    def = [VEEffectCatalog definitionForEffectID: @"sharpen"];
    PASS(def.category == VEEffectCategorySharpen,
         "sharpen is in Sharpen category");
    def = [VEEffectCatalog definitionForEffectID: @"crop"];
    PASS(def.category == VEEffectCategoryTransform,
         "crop is in Transform category");
    def = [VEEffectCatalog definitionForEffectID: @"nonexistent"];
    PASS([VEEffectCatalog categoryForEffectID: @"nonexistent"] == VEEffectCategoryOther,
         "unknown effect returns Other category");
  }

  /* --- effectsInCategory filters correctly --- */
  {
    NSArray *colorEffects = [VEEffectCatalog effectsInCategory: VEEffectCategoryColor];
    PASS(colorEffects.count >= 3,
         "Color category has at least 3 effects");
    NSArray *blurEffects = [VEEffectCatalog effectsInCategory: VEEffectCategoryBlur];
    PASS(blurEffects.count >= 1,
         "Blur category has at least 1 effect");
    NSArray *sharpenEffects = [VEEffectCatalog effectsInCategory: VEEffectCategorySharpen];
    PASS(sharpenEffects.count >= 1,
         "Sharpen category has at least 1 effect");
  }

  /* --- presets exist and create bundled effects --- */
  {
    NSArray *presets = [VEEffectCatalog allPresets];
    PASS(presets.count >= 10,
         "catalog has at least 10 presets");

    VEEffectPreset *warmTone = [VEEffectCatalog presetForPresetID: @"warm-tone"];
    PASS(warmTone != nil, "warm-tone preset exists");
    PASS([warmTone.label isEqualToString: @"Warm Tone"],
         "warm-tone has correct label");
    PASS(warmTone.effectSpecs.count >= 3,
         "warm-tone has bundled effects");

    NSArray *warmEffects = [VEEffectCatalog effectsFromPresetID: @"warm-tone"];
    PASS(warmEffects.count == 3,
         "warm-tone creates 3 effects");
    BOOL hasSaturation = NO;
    for (VEEffect *e in warmEffects)
      {
        if ([e.effectID isEqualToString: @"saturation"])
          hasSaturation = YES;
      }
    PASS(hasSaturation, "warm-tone includes saturation effect");
  }

  /* --- presetsInCategory filters correctly --- */
  {
    NSArray *looksPresets = [VEEffectCatalog presetsInCategory: VEEffectCategoryLook];
    PASS(looksPresets.count >= 6,
         "Looks category has at least 6 presets");
  }

  /* --- the names are those of the industry, and each is explained --- */
  {
    PASS_EQUAL([[VEEffectCatalog definitionForEffectID: @"lut"] label], @"LUT",
               "a LUT is called a LUT");
    PASS_EQUAL([[VEEffectCatalog definitionForEffectID: @"grade"] label],
               @"Lift, Gamma, Gain", "and grading by its three ranges");
    NSMutableArray *unexplained = [NSMutableArray array];
    for (VEEffectDefinition *definition in [VEEffectCatalog allEffects])
      {
        if ([definition.helpText length] == 0)
          [unexplained addObject: definition.effectID];
        for (VEEffectParameterSpec *spec in definition.parameters)
          if ([spec.helpText length] == 0)
            [unexplained addObject: spec.name];
      }
    PASS([unexplained count] == 0,
         "every effect and every number has a help text (not: %s)",
         [[unexplained componentsJoinedByString: @", "] UTF8String]);
  }

  /* --- a lookup table works from a file, not from numbers --- */
  {
    VEEffectDefinition *lut = [VEEffectCatalog definitionForEffectID: @"lut"];
    PASS(lut != nil && lut.needsFile, "a lookup table works from a file");
    PASS(![[VEEffectCatalog definitionForEffectID: @"brightness"] needsFile],
         "and the other effects do not");
    VEEffect *e = [VEEffectCatalog freshEffectWithID: @"lut"];
    e.filePath = @"/looks/film.cube";
    VEEffect *back = [VEEffect effectWithSerializedRepresentation:
                        [e serializedRepresentation]];
    PASS_EQUAL(back.filePath, @"/looks/film.cube",
               "its file survives saving the project");
    PASS(back.enabled, "an effect from an older project is switched on");
    NSDictionary *on = [e serializedRepresentation];
    e.enabled = NO;
    [back release];
    back = [VEEffect effectWithSerializedRepresentation:
              [e serializedRepresentation]];
    PASS(!back.enabled, "and one that is switched off stays off when saved");
    PASS(![back isEqual: [VEEffect effectWithSerializedRepresentation: on]],
         "which makes it another effect");
    PASS(![[[e copy] autorelease] enabled], "and its copy is off as well");
    [back release];
  }

  [arp release];
  return 0;
}
