/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimeRange.h"

static inline BOOL EQD(double a, double b)
{
  const double eps = 1e-9;
  return (a > b - eps) && (a < b + eps);
}

@implementation VETimeRange
{
  double _startTime;
  double _duration;
}

+ (instancetype)rangeWithStartTime:(double)start duration:(double)duration
{
  return [[self alloc] initWithStartTime: start duration: duration];
}

- (instancetype)initWithStartTime:(double)start duration:(double)duration
{
  self = [super init];
  if (self != nil)
    {
      /* negative durations would silently corrupt every downstream query */
      if (duration < 0.0)
        duration = 0.0;
      _startTime = start;
      _duration = duration;
    }
  return self;
}

- (double)endTime
{
  return _startTime + _duration;
}

- (BOOL)containsTime:(double)t
{
  return t >= _startTime && t < [self endTime];
}

- (BOOL)intersectsTimeRange:(VETimeRange *)other
{
  if (other == nil)
    return NO;
  return _startTime < [other endTime] && [other startTime] < [self endTime];
}

- (id)copyWithZone:(NSZone *)zone
{
  return [[VETimeRange allocWithZone: zone]
           initWithStartTime: _startTime duration: _duration];
}

- (NSString *)description
{
  return [NSString stringWithFormat: @"[%.3f .. %.3f]",
           _startTime, [self endTime]];
}

- (NSUInteger)hash
{
  return (NSUInteger)(_startTime * 1000.0) ^ (NSUInteger)(_duration * 1000.0);
}

- (BOOL)isEqual:(id)object
{
  if (self == object)
    return YES;
  if ([object isKindOfClass: [VETimeRange class]] == NO)
    return NO;
  VETimeRange *r = object;
  return EQD(_startTime, r->_startTime)
         && EQD(_duration, r->_duration);
}

@end
