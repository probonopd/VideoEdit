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

/* For an effect from a plugin: the MLT filter property this number is
 * written to. Nil for the built-in effects, which the engine knows. */
@property (nonatomic, readonly, copy) NSString *property;

/* One or two sentences for a tooltip on what the number does. English;
 * the interface shows _(spec.helpText). Nil when a plugin gives none. */
@property (nonatomic, readonly, copy) NSString *helpText;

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

/* For an effect from a plugin: the MLT filter it stands for. Nil for the
 * built-in effects. */
@property (nonatomic, readonly, copy) NSString *service;

/* What the effect does and when to use it, for a tooltip. English; the
 * interface shows _(definition.helpText). Nil when a plugin gives none. */
@property (nonatomic, readonly, copy) NSString *helpText;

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
/* The extensions of the LUT files that the LUT effect reads. */
+ (NSArray<NSString *> *)lookupTableFileTypes;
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

/* Effects described by .veeffect files (SPEC 40): a plist naming an id,
 * a label, a category, the MLT filter and its numbers with the filter
 * property each is written to, and "help" texts for either. The catalogue reads the Effects folder of
 * VideoEdit in every Library domain by itself; this adds another folder.
 * A file that is broken, or whose id is already taken, is skipped.
 * Returns how many effects were added. */
+ (NSUInteger)addPluginsFromDirectory:(NSString *)directory;

/* Create a bundle of effects from a preset */
+ (NSArray<VEEffect *> *)effectsFromPresetID:(NSString *)presetID;

@end
