/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Generic time -> double track with linear interpolation. Times are in
 * seconds relative to the owning clip's start; callers translate. Used for
 * volume, opacity, position, scale, rotation (SPEC 24). */
@interface VEKeyframes : NSObject <NSCopying>

@property (nonatomic, readonly) NSUInteger count;
@property (nonatomic, readonly) BOOL isEmpty;

/* Inserting at an existing time replaces that key. */
- (void)setValue:(double)value atTime:(double)time;

- (double)valueAtTime:(double)time;

/* No-op when no key exists at that time. */
- (void)removeValueAtTime:(double)time;

/* Sorted ascending. */
- (NSArray<NSNumber *> *)keyTimes;

+ (instancetype)keyframesWithSerializedRepresentation:(id)plist;
- (NSArray *)serializedRepresentation;

@end
