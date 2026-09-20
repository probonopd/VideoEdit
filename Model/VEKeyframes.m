/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEKeyframes.h"

@implementation VEKeyframes
{
  /* kept sorted by time at all times; small N makes linear ops fine */
  NSMutableArray<NSNumber *> *_times;
  NSMutableArray<NSNumber *> *_values;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _times = [NSMutableArray new];
      _values = [NSMutableArray new];
    }
  return self;
}

- (NSUInteger)count
{
  return [_times count];
}

- (BOOL)isEmpty
{
  return [_times count] == 0;
}

/* Index of a key at exactly t (within epsilon), or NSNotFound. */
- (NSUInteger)indexOfKeyAtTime:(double)t
{
  const double eps = 1e-9;
  for (NSUInteger i = 0; i < [_times count]; i++)
    {
      double k = _times[i].doubleValue;
      if (k > t + eps)
        break;
      if (k > t - eps)
        return i;
    }
  return NSNotFound;
}

- (void)dealloc
{
  [_times release];
  [_values release];
  [super dealloc];
}

- (void)setValue:(double)value atTime:(double)time
{
  NSUInteger i = [self indexOfKeyAtTime: time];
  if (i != NSNotFound)
    {
      _values[i] = @(value);
      return;
    }
  NSUInteger insert = [_times count];
  for (NSUInteger j = 0; j < [_times count]; j++)
    {
      if (_times[j].doubleValue > time)
        {
          insert = j;
          break;
        }
    }
  [_times insertObject: @(time) atIndex: insert];
  [_values insertObject: @(value) atIndex: insert];
}

- (double)valueAtTime:(double)time
{
  NSUInteger n = [_times count];
  if (n == 0)
    return 0.0;

  /* constant outside the keyed range keeps fades/holds predictable */
  if (time <= _times[0].doubleValue)
    return _values[0].doubleValue;
  if (time >= _times[n - 1].doubleValue)
    return _values[n - 1].doubleValue;

  for (NSUInteger i = 1; i < n; i++)
    {
      double t1 = _times[i - 1].doubleValue;
      double t2 = _times[i].doubleValue;
      if (time <= t2)
        {
          double v1 = _values[i - 1].doubleValue;
          double v2 = _values[i].doubleValue;
          double f = (time - t1) / (t2 - t1);
          return v1 + (v2 - v1) * f;
        }
    }
  return _values[n - 1].doubleValue;
}

- (void)removeValueAtTime:(double)time
{
  NSUInteger i = [self indexOfKeyAtTime: time];
  if (i != NSNotFound)
    {
      [_times removeObjectAtIndex: i];
      [_values removeObjectAtIndex: i];
    }
}

- (NSArray<NSNumber *> *)keyTimes
{
  return [_times copy];
}

- (NSArray *)serializedRepresentation
{
  NSMutableArray *out = [NSMutableArray arrayWithCapacity: [_times count]];
  for (NSUInteger i = 0; i < [_times count]; i++)
    [out addObject: @{ @"time": _times[i], @"value": _values[i] }];
  return out;
}

+ (instancetype)keyframesWithSerializedRepresentation:(id)plist
{
  VEKeyframes *kf = [[self alloc] init];
  if ([plist isKindOfClass: [NSArray class]] == NO)
    return kf;
  for (NSDictionary *d in plist)
    {
      if ([d isKindOfClass: [NSDictionary class]] == NO)
        continue;
      [kf setValue:[d[@"value"] doubleValue]
             atTime:[d[@"time"] doubleValue]];
    }
  return kf;
}

- (id)copyWithZone:(NSZone *)zone
{
  VEKeyframes *copy = [[VEKeyframes allocWithZone: zone] init];
  copy->_times = [_times mutableCopy];
  copy->_values = [_values mutableCopy];
  return copy;
}

@end
