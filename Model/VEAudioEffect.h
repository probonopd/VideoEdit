/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Audio effect types (SPEC 19). */
typedef NS_ENUM(NSInteger, VEAudioEffectType) {
  VEAudioEffectTypeEQ,              /* a gain in dB, and called so */
  VEAudioEffectTypeCompressor,
  VEAudioEffectTypeReverb,
  VEAudioEffectTypeNoiseReduction,  /* a noise gate, and called so */
  /* Brings a clip to a target loudness, so background music and speech
   * sit at a comparable level without manual gain matching. */
  VEAudioEffectTypeNormalize
};

/* One audio effect instance attached to a clip (SPEC 19). */
@interface VEAudioEffect : NSObject <NSCopying>

@property (nonatomic, assign) VEAudioEffectType effectType;
/* Retained rather than copied: the parameters are changed in place while
 * a slider moves, and a copy of a mutable dictionary is immutable. */
@property (nonatomic, retain) NSMutableDictionary<NSString *, NSNumber *> *params;

/* YES unless somebody switched the effect off to compare; its numbers stay. */
@property (nonatomic, assign) BOOL enabled;

+ (instancetype)audioEffectWithType:(VEAudioEffectType)type
                             params:(NSDictionary<NSString *, NSNumber *> *)params;
+ (instancetype)audioEffectWithSerializedRepresentation:(NSDictionary *)dict;
+ (NSString *)effectIDForType:(VEAudioEffectType)type;
+ (VEAudioEffectType)typeForEffectID:(NSString *)effectID;
+ (NSString *)humanLabelForType:(VEAudioEffectType)type;

/* The numbers an effect of this type has, in the order to show them, what
 * each is called, and what the effect and its numbers do, in one or two
 * sentences for a tooltip. All in English: the interface shows _(text). */
+ (NSArray<NSString *> *)parameterNamesForType:(VEAudioEffectType)type;
+ (NSString *)labelForParameter:(NSString *)name
                         ofType:(VEAudioEffectType)type;
/* The least, the most and the first value of a number. */
+ (NSArray<NSNumber *> *)rangeOfParameter:(NSString *)name
                                   ofType:(VEAudioEffectType)type;
+ (NSString *)helpTextForType:(VEAudioEffectType)type;
+ (NSString *)helpTextForParameter:(NSString *)name
                            ofType:(VEAudioEffectType)type;

- (double)valueForParameterNamed:(NSString *)name;
- (void)setNumber:(double)value forParameterNamed:(NSString *)name;

- (NSDictionary *)serializedRepresentation;

@end
