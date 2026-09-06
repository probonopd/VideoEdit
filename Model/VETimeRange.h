/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Seconds-based time interval used across the model layer. Kept as its own
 * object so timeline queries, layout math and persistence share one
 * half-open range convention instead of ad-hoc double pairs. */

@interface VETimeRange : NSObject <NSCopying>

@property (nonatomic, readonly) double startTime;
@property (nonatomic, readonly) double duration;

+ (instancetype)rangeWithStartTime:(double)start
                          duration:(double)duration;
- (instancetype)initWithStartTime:(double)start
                         duration:(double)duration;

- (double)endTime;

/* Half-open [start, end): a clip ending exactly at the query start does not
 * intersect. This keeps adjacent clips from being returned twice by range
 * queries that walk the timeline left to right. */
- (BOOL)containsTime:(double)t;
- (BOOL)intersectsTimeRange:(VETimeRange *)other;

@end
