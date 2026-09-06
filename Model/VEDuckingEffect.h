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

/* How much to reduce background audio volume, expressed as a linear
 * multiplier (0.0 = full reduction to silence, 1.0 = no reduction).
 * Maps to 0-20 dB reduction in the UI. Default is 0.5 (50% reduction,
 * roughly -6dB). */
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
