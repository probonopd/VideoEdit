/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Audio effect types (SPEC 19). */
typedef NS_ENUM(NSInteger, VEAudioEffectType) {
  VEAudioEffectTypeEQ,
  VEAudioEffectTypeCompressor,
  VEAudioEffectTypeReverb,
  VEAudioEffectTypeNoiseReduction
};

/* One audio effect instance attached to a clip (SPEC 19). */
@interface VEAudioEffect : NSObject <NSCopying>

@property (nonatomic, assign) VEAudioEffectType effectType;
@property (nonatomic, copy) NSMutableDictionary<NSString *, NSNumber *> *params;

+ (instancetype)audioEffectWithType:(VEAudioEffectType)type
                             params:(NSDictionary<NSString *, NSNumber *> *)params;
+ (instancetype)audioEffectWithSerializedRepresentation:(NSDictionary *)dict;
+ (NSString *)effectIDForType:(VEAudioEffectType)type;
+ (VEAudioEffectType)typeForEffectID:(NSString *)effectID;
+ (NSString *)humanLabelForType:(VEAudioEffectType)type;

- (double)valueForParameterNamed:(NSString *)name;
- (void)setNumber:(double)value forParameterNamed:(NSString *)name;

- (NSDictionary *)serializedRepresentation;

@end
