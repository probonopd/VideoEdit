/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEEffectCatalog.h"

NSString *VEEffectCategoryDisplayName(VEEffectCategory category)
{
  switch (category)
    {
      case VEEffectCategoryColor: return @"Color";
      case VEEffectCategoryBlur: return @"Blur";
      case VEEffectCategoryDistort: return @"Distort";
      case VEEffectCategorySharpen: return @"Sharpen";
      case VEEffectCategoryTransform: return @"Transform";
      case VEEffectCategoryLook: return @"Looks";
      case VEEffectCategoryOther: return @"Other";
    }
  return @"Other";
}

@implementation VEEffectParameterSpec
{
  NSString *_name;
}

@synthesize name = _name;
@synthesize defaultValue = _defaultValue;
@synthesize minimumValue = _minimumValue;
@synthesize maximumValue = _maximumValue;

- (instancetype)initWithName:(NSString *)name
                  default:(double)def
                      min:(double)minV
                      max:(double)maxV
{
  self = [super init];
  if (self != nil)
    {
      _name = [name copy];
      _defaultValue = def;
      _minimumValue = minV;
      _maximumValue = maxV;
    }
  return self;
}

@end

@implementation VEEffectDefinition
{
  NSDictionary<NSString *, VEEffectParameterSpec *> *_byName;
  BOOL _needsFile;
}

@synthesize effectID = _effectID;
@synthesize needsFile = _needsFile;
@synthesize label = _label;
@synthesize category = _category;
@synthesize parameters = _parameters;

- (instancetype)initWithID:(NSString *)effectID
                      label:(NSString *)label
                    category:(VEEffectCategory)category
                 parameters:(NSArray<VEEffectParameterSpec *> *)params
{
  self = [super init];
  if (self != nil)
    {
      _effectID = [effectID copy];
      _label = [label copy];
      _category = category;
      _parameters = [params copy];
      NSMutableDictionary *byName = [NSMutableDictionary dictionary];
      for (VEEffectParameterSpec *p in params)
        byName[p.name] = p;
      _byName = [byName retain];
      /* Only the lookup table works from a file so far. */
      _needsFile = [effectID isEqualToString: @"lut"];
    }
  return self;
}

- (VEEffectParameterSpec *)parameterNamed:(NSString *)name
{
  return _byName[name];
}

@end

@implementation VEEffectPreset

@synthesize presetID = _presetID;
@synthesize label = _label;
@synthesize categoryName = _categoryName;
@synthesize effectSpecs = _effectSpecs;

- (instancetype)initWithID:(NSString *)presetID
                      label:(NSString *)label
               categoryName:(NSString *)categoryName
                effectSpecs:(NSArray<NSDictionary<NSString *, id> *> *)effectSpecs
{
  self = [super init];
  if (self != nil)
    {
      _presetID = [presetID copy];
      _label = [label copy];
      _categoryName = [categoryName copy];
      _effectSpecs = [effectSpecs copy];
    }
  return self;
}

@end

/* Built once per process; model objects are main-thread-only per SPEC 37,
 * so no locking is needed here. */
static NSArray<VEEffectDefinition *> *VEEffectCatalogDefinitions(void)
{
  static NSArray *defs = nil;
  if (defs == nil)
    {
      VEEffectParameterSpec *bLevel =
        [[VEEffectParameterSpec alloc] initWithName: @"level"
                                            default: 1.0 min: 0.0 max: 3.0];
      VEEffectParameterSpec *cLevel =
        [[VEEffectParameterSpec alloc] initWithName: @"level"
                                            default: 1.0 min: 0.0 max: 2.0];
      VEEffectParameterSpec *sLevel =
        [[VEEffectParameterSpec alloc] initWithName: @"level"
                                            default: 1.0 min: 0.0 max: 2.0];
      VEEffectParameterSpec *blurRadius =
        [[VEEffectParameterSpec alloc] initWithName: @"radius"
                                            default: 0.0 min: 0.0 max: 50.0];
      /* crop is percent of frame per edge so it survives resolution changes */
      VEEffectParameterSpec *cropLeft =
        [[VEEffectParameterSpec alloc] initWithName: @"left"
                                            default: 0.0 min: 0.0 max: 100.0];
      VEEffectParameterSpec *cropTop =
        [[VEEffectParameterSpec alloc] initWithName: @"top"
                                            default: 0.0 min: 0.0 max: 100.0];
      VEEffectParameterSpec *cropRight =
        [[VEEffectParameterSpec alloc] initWithName: @"right"
                                            default: 0.0 min: 0.0 max: 100.0];
      VEEffectParameterSpec *cropBottom =
        [[VEEffectParameterSpec alloc] initWithName: @"bottom"
                                            default: 0.0 min: 0.0 max: 100.0];
      VEEffectParameterSpec *resizeWidth =
        [[VEEffectParameterSpec alloc] initWithName: @"width"
                                           default: 1920.0
                                               min: 16.0 max: 7680.0];
      VEEffectParameterSpec *resizeHeight =
        [[VEEffectParameterSpec alloc] initWithName: @"height"
                                           default: 1080.0
                                               min: 16.0 max: 4320.0];
      VEEffectParameterSpec *opacityLevel =
        [[VEEffectParameterSpec alloc] initWithName: @"opacity"
                                            default: 1.0 min: 0.0 max: 1.0];
      /* A grade in three bands per channel: what the shadows, the
       * middle and the highlights do. Neutral is lift 0, gamma 1,
       * gain 1. */
      NSMutableArray<VEEffectParameterSpec *> *gradeParameters =
        [NSMutableArray array];
      for (NSString *channel in @[ @"r", @"g", @"b" ])
        [gradeParameters addObject:
          [[VEEffectParameterSpec alloc]
              initWithName: [@"lift-" stringByAppendingString: channel]
                   default: 0.0 min: 0.0 max: 0.5]];
      for (NSString *channel in @[ @"r", @"g", @"b" ])
        [gradeParameters addObject:
          [[VEEffectParameterSpec alloc]
              initWithName: [@"gamma-" stringByAppendingString: channel]
                   default: 1.0 min: 0.1 max: 3.0]];
      for (NSString *channel in @[ @"r", @"g", @"b" ])
        [gradeParameters addObject:
          [[VEEffectParameterSpec alloc]
              initWithName: [@"gain-" stringByAppendingString: channel]
                   default: 1.0 min: 0.0 max: 3.0]];

      /* A shape the picture is kept inside of: where its middle sits
       * and how large it is, as fractions of the frame, and how soft its
       * edge is. 0 is a rectangle, 1 an ellipse. */
      NSArray<VEEffectParameterSpec *> *maskParameters = @[
        [[VEEffectParameterSpec alloc] initWithName: @"ellipse"
                                            default: 1.0 min: 0.0 max: 1.0],
        [[VEEffectParameterSpec alloc] initWithName: @"center-x"
                                            default: 0.5 min: 0.0 max: 1.0],
        [[VEEffectParameterSpec alloc] initWithName: @"center-y"
                                            default: 0.5 min: 0.0 max: 1.0],
        [[VEEffectParameterSpec alloc] initWithName: @"width"
                                            default: 0.6 min: 0.0 max: 1.0],
        [[VEEffectParameterSpec alloc] initWithName: @"height"
                                            default: 0.6 min: 0.0 max: 1.0],
        [[VEEffectParameterSpec alloc] initWithName: @"softness"
                                            default: 0.05 min: 0.0 max: 0.5]
      ];

      /* Kelvin like a camera's white balance: lower is warmer. */
      VEEffectParameterSpec *temperatureKelvin =
        [[VEEffectParameterSpec alloc] initWithName: @"kelvin"
                                            default: 6500.0
                                                min: 2000.0
                                                max: 12000.0];
      /* Stops, as on a camera; zero leaves the picture alone. */
      VEEffectParameterSpec *exposureStops =
        [[VEEffectParameterSpec alloc] initWithName: @"stops"
                                            default: 0.0 min: -3.0 max: 3.0];
      VEEffectParameterSpec *sharpenAmount =
        [[VEEffectParameterSpec alloc] initWithName: @"amount"
                                            default: 0.0 min: 0.0 max: 5.0];

      defs = @[
        [[VEEffectDefinition alloc] initWithID: @"brightness"
                                         label: @"Brightness"
                                       category: VEEffectCategoryColor
                                    parameters: @[ bLevel ]],
        [[VEEffectDefinition alloc] initWithID: @"contrast"
                                         label: @"Contrast"
                                       category: VEEffectCategoryColor
                                    parameters: @[ cLevel ]],
        [[VEEffectDefinition alloc] initWithID: @"saturation"
                                         label: @"Saturation"
                                       category: VEEffectCategoryColor
                                    parameters: @[ sLevel ]],
        [[VEEffectDefinition alloc] initWithID: @"mask"
                                         label: @"Shape Mask"
                                       category: VEEffectCategoryTransform
                                    parameters: maskParameters],
        [[VEEffectDefinition alloc] initWithID: @"lut"
                                         label: @"Lookup Table"
                                       category: VEEffectCategoryLook
                                    parameters: @[]],
        [[VEEffectDefinition alloc] initWithID: @"grade"
                                         label: @"Color Grade"
                                       category: VEEffectCategoryColor
                                    parameters: gradeParameters],
        [[VEEffectDefinition alloc] initWithID: @"temperature"
                                         label: @"Color Temperature"
                                       category: VEEffectCategoryColor
                                    parameters: @[ temperatureKelvin ]],
        [[VEEffectDefinition alloc] initWithID: @"exposure"
                                         label: @"Exposure"
                                       category: VEEffectCategoryColor
                                    parameters: @[ exposureStops ]],
        [[VEEffectDefinition alloc] initWithID: @"blur"
                                         label: @"Blur"
                                       category: VEEffectCategoryBlur
                                    parameters: @[ blurRadius ]],
        [[VEEffectDefinition alloc] initWithID: @"crop"
                                         label: @"Crop"
                                       category: VEEffectCategoryTransform
                                    parameters:
                                        @[ cropLeft, cropTop,
                                           cropRight, cropBottom ]],
        [[VEEffectDefinition alloc] initWithID: @"resize"
                                         label: @"Resize"
                                       category: VEEffectCategoryTransform
                                    parameters:
                                        @[ resizeWidth, resizeHeight ]],
        [[VEEffectDefinition alloc] initWithID: @"opacity"
                                         label: @"Opacity"
                                       category: VEEffectCategoryColor
                                    parameters: @[ opacityLevel ]],
        [[VEEffectDefinition alloc] initWithID: @"sharpen"
                                         label: @"Sharpen"
                                       category: VEEffectCategorySharpen
                                    parameters: @[ sharpenAmount ]]
      ];
    }
  return defs;
}

static NSArray<VEEffectPreset *> *VEEffectCatalogPresets(void)
{
  static NSArray *presets = nil;
  if (presets == nil)
    {
      presets = @[
        /* Looks/Presets combine multiple effects */
        [[VEEffectPreset alloc] initWithID: @"warm-tone"
                                     label: @"Warm Tone"
                              categoryName: @"Looks"
                               effectSpecs: @[
                                 @{@"effectID": @"brightness", @"params": @{@"level": @1.1}},
                                 @{@"effectID": @"saturation", @"params": @{@"level": @1.3}},
                                 @{@"effectID": @"contrast", @"params": @{@"level": @1.05}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"cool-tone"
                                     label: @"Cool Tone"
                              categoryName: @"Looks"
                               effectSpecs: @[
                                 @{@"effectID": @"brightness", @"params": @{@"level": @0.95}},
                                 @{@"effectID": @"saturation", @"params": @{@"level": @1.1}},
                                 @{@"effectID": @"contrast", @"params": @{@"level": @1.1}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"vintage"
                                     label: @"Vintage"
                              categoryName: @"Looks"
                               effectSpecs: @[
                                 @{@"effectID": @"brightness", @"params": @{@"level": @1.0}},
                                 @{@"effectID": @"saturation", @"params": @{@"level": @0.7}},
                                 @{@"effectID": @"contrast", @"params": @{@"level": @1.15}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"dramatic"
                                     label: @"Dramatic"
                              categoryName: @"Looks"
                               effectSpecs: @[
                                 @{@"effectID": @"brightness", @"params": @{@"level": @0.9}},
                                 @{@"effectID": @"saturation", @"params": @{@"level": @1.4}},
                                 @{@"effectID": @"contrast", @"params": @{@"level": @1.3}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"fade"
                                     label: @"Faded"
                              categoryName: @"Looks"
                               effectSpecs: @[
                                 @{@"effectID": @"brightness", @"params": @{@"level": @1.15}},
                                 @{@"effectID": @"saturation", @"params": @{@"level": @0.6}},
                                 @{@"effectID": @"contrast", @"params": @{@"level": @0.85}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"vivid"
                                     label: @"Vivid"
                              categoryName: @"Looks"
                               effectSpecs: @[
                                 @{@"effectID": @"brightness", @"params": @{@"level": @1.05}},
                                 @{@"effectID": @"saturation", @"params": @{@"level": @1.5}},
                                 @{@"effectID": @"contrast", @"params": @{@"level": @1.15}}
                               ]],
        /* Blur Presets */
        [[VEEffectPreset alloc] initWithID: @"soft-blur"
                                     label: @"Soft Blur"
                              categoryName: @"Blur"
                               effectSpecs: @[
                                 @{@"effectID": @"blur", @"params": @{@"radius": @5.0}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"heavy-blur"
                                     label: @"Heavy Blur"
                              categoryName: @"Blur"
                               effectSpecs: @[
                                 @{@"effectID": @"blur", @"params": @{@"radius": @20.0}}
                               ]],
        /* Sharpen Presets */
        [[VEEffectPreset alloc] initWithID: @"subtle-sharpen"
                                     label: @"Subtle Sharpen"
                              categoryName: @"Sharpen"
                               effectSpecs: @[
                                 @{@"effectID": @"sharpen", @"params": @{@"amount": @0.5}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"strong-sharpen"
                                     label: @"Strong Sharpen"
                              categoryName: @"Sharpen"
                               effectSpecs: @[
                                 @{@"effectID": @"sharpen", @"params": @{@"amount": @2.5}}
                               ]],
      ];
    }
  return presets;
}

@implementation VEEffectCatalog

+ (NSArray<VEEffectDefinition *> *)allEffects
{
  return VEEffectCatalogDefinitions();
}

+ (NSArray<VEEffectDefinition *> *)effectsInCategory:(VEEffectCategory)category
{
  NSMutableArray *result = [NSMutableArray array];
  for (VEEffectDefinition *d in VEEffectCatalogDefinitions())
    {
      if (d.category == category)
        [result addObject: d];
    }
  return result;
}

+ (NSArray<VEEffectPreset *> *)allPresets
{
  return VEEffectCatalogPresets();
}

+ (NSArray<VEEffectPreset *> *)presetsInCategory:(VEEffectCategory)category
{
  NSString *catName = VEEffectCategoryDisplayName(category);
  NSMutableArray *result = [NSMutableArray array];
  for (VEEffectPreset *p in VEEffectCatalogPresets())
    {
      if ([p.categoryName isEqualToString: catName])
        [result addObject: p];
    }
  return result;
}

+ (VEEffectDefinition *)definitionForEffectID:(NSString *)effectID
{
  for (VEEffectDefinition *d in VEEffectCatalogDefinitions())
    {
      if ([d.effectID isEqualToString: effectID])
        return d;
    }
  return nil;
}

+ (VEEffectPreset *)presetForPresetID:(NSString *)presetID
{
  for (VEEffectPreset *p in VEEffectCatalogPresets())
    {
      if ([p.presetID isEqualToString: presetID])
        return p;
    }
  return nil;
}

+ (BOOL)containsEffectWithID:(NSString *)effectID
{
  return [self definitionForEffectID: effectID] != nil;
}

+ (NSString *)humanLabelForEffectID:(NSString *)effectID
{
  return [self definitionForEffectID: effectID].label;
}

+ (VEEffectCategory)categoryForEffectID:(NSString *)effectID
{
  VEEffectDefinition *d = [self definitionForEffectID: effectID];
  return d ? d.category : VEEffectCategoryOther;
}

+ (VEEffect *)freshEffectWithID:(NSString *)effectID
{
  VEEffectDefinition *d = [self definitionForEffectID: effectID];
  if (d == nil)
    return nil;
  NSMutableDictionary *params = [NSMutableDictionary dictionary];
  for (VEEffectParameterSpec *p in d.parameters)
    params[p.name] = @(p.defaultValue);
  return [VEEffect effectWithID: effectID params: params];
}

+ (NSArray<VEEffect *> *)effectsFromPresetID:(NSString *)presetID
{
  VEEffectPreset *preset = [self presetForPresetID: presetID];
  if (preset == nil)
    return nil;
  NSMutableArray *effects = [NSMutableArray array];
  for (NSDictionary<NSString *, id> *spec in preset.effectSpecs)
    {
      NSString *eid = spec[@"effectID"];
      NSDictionary *params = spec[@"params"];
      if (eid != nil)
        {
          VEEffect *e = [VEEffect effectWithID: eid params: params];
          [effects addObject: e];
        }
    }
  return effects;
}

@end
