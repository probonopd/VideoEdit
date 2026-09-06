/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* A single keyframe for speed ramping: time (in seconds relative to clip
 * start) and the speed multiplier at that time. */
@interface VESpeedKeyframe : NSObject <NSCopying>

@property (nonatomic, assign) double time;
@property (nonatomic, assign) double speed;

+ (instancetype)keyframeWithTime:(double)time speed:(double)speed;
- (instancetype)initWithTime:(double)time speed:(double)speed;

- (NSDictionary *)serializedRepresentation;
+ (instancetype)keyframeWithSerializedRepresentation:(NSDictionary *)dict;

@end
