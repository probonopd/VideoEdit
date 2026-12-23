/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Stores audio ducking configuration for a clip (SPEC 20).
 * When ducking is enabled on a foreground clip, background audio
 * clips will have their volume reduced during the foreground clip's
 * active timeline range. */
@interface VEDuckingEffect : NSObject <NSCopying>

@property (nonatomic, assign, getter=isEnabled) BOOL enabled;

/* How much of the background sound is taken away: 0.0 leaves it as it is,
 * 1.0 is silence. The sound is multiplied by 1 - reduction, so the default
 * of 0.5 makes it about 6 dB quieter. The inspector shows percent. */
@property (nonatomic, assign) double reduction;

/* Duration in seconds for the volume fade in/out when ducking starts
 * and ends. Range: 0.1 to 2.0 seconds. Default is 0.3 seconds. */
@property (nonatomic, assign) double transitionDuration;

+ (instancetype)duckingEffect;

- (instancetype)initWithReduction:(double)reduction
                transitionDuration:(double)transitionDuration;

- (NSDictionary *)serializedRepresentation;

+ (instancetype)duckingEffectWithSerializedRepresentation:(NSDictionary *)dict;

@end
