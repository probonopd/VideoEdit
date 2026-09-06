/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEEffect.h"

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
@property (nonatomic, readonly, copy) NSArray<VEEffectParameterSpec *> *parameters;

- (VEEffectParameterSpec *)parameterNamed:(NSString *)name;

@end

/* Static registry of the curated effect set: brightness, contrast,
 * saturation, blur, crop, resize, opacity. */
@interface VEEffectCatalog : NSObject

+ (NSArray<VEEffectDefinition *> *)allEffects;
+ (VEEffectDefinition *)definitionForEffectID:(NSString *)effectID;
+ (BOOL)containsEffectWithID:(NSString *)effectID;
+ (NSString *)humanLabelForEffectID:(NSString *)effectID;

/* New instance pre-filled with default parameter values; nil for unknown
 * IDs so callers can fail visibly on bad data. */
+ (VEEffect *)freshEffectWithID:(NSString *)effectID;

@end
