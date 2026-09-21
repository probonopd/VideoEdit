/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEEffect.h"

typedef NS_ENUM(NSInteger, VEEffectCategory) {
  VEEffectCategoryColor,
  VEEffectCategoryBlur,
  VEEffectCategoryDistort,
  VEEffectCategorySharpen,
  VEEffectCategoryTransform,
  VEEffectCategoryLook,
  VEEffectCategoryOther
};

NSString *VEEffectCategoryDisplayName(VEEffectCategory category);

/* One tunable parameter of an effect: slider bounds and neutral value for
 * the inspector UI. */
@interface VEEffectParameterSpec : NSObject

@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly) double defaultValue;
@property (nonatomic, readonly) double minimumValue;
@property (nonatomic, readonly) double maximumValue;

@end

/* A curated effect as offered to the user (SPEC 17): stable ID plus human
 * label and its parameter specs. The engine maps effectID to MLT filters;
 * the model only stores IDs and numbers. */
@interface VEEffectDefinition : NSObject

@property (nonatomic, readonly, copy) NSString *effectID;
@property (nonatomic, readonly, copy) NSString *label;
@property (nonatomic, readonly) VEEffectCategory category;
@property (nonatomic, readonly, copy) NSArray<VEEffectParameterSpec *> *parameters;

/* YES when the effect works from a file the user picks (a lookup table),
 * so the inspector offers a file rather than only sliders. */
@property (nonatomic, readonly) BOOL needsFile;

- (VEEffectParameterSpec *)parameterNamed:(NSString *)name;

@end

/* A preset "Look" effect that combines multiple underlying effects. */
@interface VEEffectPreset : NSObject

@property (nonatomic, readonly, copy) NSString *presetID;
@property (nonatomic, readonly, copy) NSString *label;
@property (nonatomic, readonly, copy) NSString *categoryName;
@property (nonatomic, readonly, copy) NSArray<NSDictionary<NSString *, id> *> *effectSpecs;

@end

/* Static registry of the curated effect set: brightness, contrast,
 * saturation, blur, crop, resize, opacity. */
@interface VEEffectCatalog : NSObject

+ (NSArray<VEEffectDefinition *> *)allEffects;
+ (NSArray<VEEffectDefinition *> *)effectsInCategory:(VEEffectCategory)category;
+ (NSArray<VEEffectPreset *> *)allPresets;
+ (NSArray<VEEffectPreset *> *)presetsInCategory:(VEEffectCategory)category;
+ (VEEffectDefinition *)definitionForEffectID:(NSString *)effectID;
+ (VEEffectPreset *)presetForPresetID:(NSString *)presetID;
+ (BOOL)containsEffectWithID:(NSString *)effectID;
+ (NSString *)humanLabelForEffectID:(NSString *)effectID;
+ (VEEffectCategory)categoryForEffectID:(NSString *)effectID;

/* New instance pre-filled with default parameter values; nil for unknown
 * IDs so callers can fail visibly on bad data. */
+ (VEEffect *)freshEffectWithID:(NSString *)effectID;

/* Create a bundle of effects from a preset */
+ (NSArray<VEEffect *> *)effectsFromPresetID:(NSString *)presetID;

@end
