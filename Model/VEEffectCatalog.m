/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEEffectCatalog.h"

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
}

@synthesize effectID = _effectID;
@synthesize label = _label;
@synthesize parameters = _parameters;

- (instancetype)initWithID:(NSString *)effectID
                     label:(NSString *)label
                parameters:(NSArray<VEEffectParameterSpec *> *)params
{
  self = [super init];
  if (self != nil)
    {
      _effectID = [effectID copy];
      _label = [label copy];
      _parameters = [params copy];
      NSMutableDictionary *byName = [NSMutableDictionary dictionary];
      for (VEEffectParameterSpec *p in params)
        byName[p.name] = p;
      _byName = [byName retain];
    }
  return self;
}

- (VEEffectParameterSpec *)parameterNamed:(NSString *)name
{
  return _byName[name];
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

      defs = @[
        [[VEEffectDefinition alloc] initWithID: @"brightness"
                                         label: @"Brightness"
                                    parameters: @[ bLevel ]],
        [[VEEffectDefinition alloc] initWithID: @"contrast"
                                         label: @"Contrast"
                                    parameters: @[ cLevel ]],
        [[VEEffectDefinition alloc] initWithID: @"saturation"
                                         label: @"Saturation"
                                    parameters: @[ sLevel ]],
        [[VEEffectDefinition alloc] initWithID: @"blur"
                                         label: @"Blur"
                                    parameters: @[ blurRadius ]],
        [[VEEffectDefinition alloc] initWithID: @"crop"
                                         label: @"Crop"
                                    parameters:
                                        @[ cropLeft, cropTop,
                                           cropRight, cropBottom ]],
        [[VEEffectDefinition alloc] initWithID: @"resize"
                                         label: @"Resize"
                                    parameters:
                                        @[ resizeWidth, resizeHeight ]],
        [[VEEffectDefinition alloc] initWithID: @"opacity"
                                         label: @"Opacity"
                                    parameters: @[ opacityLevel ]]
      ];
    }
  return defs;
}

@implementation VEEffectCatalog

+ (NSArray<VEEffectDefinition *> *)allEffects
{
  return VEEffectCatalogDefinitions();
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

+ (BOOL)containsEffectWithID:(NSString *)effectID
{
  return [self definitionForEffectID: effectID] != nil;
}

+ (NSString *)humanLabelForEffectID:(NSString *)effectID
{
  return [self definitionForEffectID: effectID].label;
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

@end
