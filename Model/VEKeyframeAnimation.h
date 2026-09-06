/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Manages keyframe animation state for a single property (e.g., "volume",
 * "opacity"). Tracks whether keyframe mode is enabled for this property and
 * provides a VEKeyframes-compatible interface backed by a time-sorted
 * keyframe store (SPEC 24). */
@interface VEKeyframeAnimation : NSObject <NSCopying>

@property (nonatomic, readonly) NSString *propertyName;
@property (nonatomic, assign) BOOL keyframeModeEnabled;
@property (nonatomic, readonly) NSUInteger count;

- (instancetype)initWithPropertyName:(NSString *)name;

- (void)addKeyframeAtTime:(double)time value:(double)value;
- (void)removeKeyframeAtTime:(double)time;
- (double)valueAtTime:(double)time;
- (NSArray<NSNumber *> *)timesSorted;

@property (nonatomic, readonly) BOOL hasKeyframes;
- (void)clearAllKeyframes;

+ (instancetype)animationWithSerializedRepresentation:(id)plist
                                          propertyName:(NSString *)name;
- (NSArray *)serializedRepresentation;

@end
