/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Generic time -> double track with linear interpolation. Times are in
 * seconds relative to the owning clip's start; callers translate. Used for
 * volume, opacity, position, scale, rotation (SPEC 24). */
/* How a value travels from one key to the next: in a straight line,
 * easing in and out, or staying put until the next key. */
typedef NS_ENUM(NSInteger, VEKeyframeStyle)
{
  VEKeyframeStyleLinear = 0,
  VEKeyframeStyleSmooth = 1,
  VEKeyframeStyleHold = 2
};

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

/* The style a key leaves with; the value between two keys follows the
 * style of the first of them. */
- (VEKeyframeStyle)styleAtTime:(double)time;
- (void)setStyle:(VEKeyframeStyle)style atTime:(double)time;
- (void)setStyleForAllKeys:(VEKeyframeStyle)style;

/* The same course counted from a later or earlier start; what lies before
 * the new start is dropped, the value it had there is kept. In the
 * middle of a curve that eases, the key it began with stays, at a time
 * before 0. */
- (void)moveStartTo:(double)time;

+ (instancetype)keyframesWithSerializedRepresentation:(id)plist;
- (NSArray *)serializedRepresentation;

@end
