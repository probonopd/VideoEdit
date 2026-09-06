/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeedKeyframe.h"

@implementation VESpeedKeyframe

+ (instancetype)keyframeWithTime:(double)time speed:(double)speed
{
  return [[[self alloc] initWithTime: time speed: speed] autorelease];
}

- (instancetype)initWithTime:(double)time speed:(double)speed
{
  self = [super init];
  if (self != nil)
    {
      _time = time;
      _speed = speed;
    }
  return self;
}

- (NSDictionary *)serializedRepresentation
{
  return @{ @"time": @(_time), @"speed": @(_speed) };
}

+ (instancetype)keyframeWithSerializedRepresentation:(NSDictionary *)dict
{
  if (![dict isKindOfClass: [NSDictionary class]])
    return nil;
  double time = [dict[@"time"] doubleValue];
  double speed = [dict[@"speed"] doubleValue];
  return [self keyframeWithTime: time speed: speed];
}

- (id)copyWithZone:(NSZone *)zone
{
  return [[VESpeedKeyframe allocWithZone: zone] initWithTime: _time speed: _speed];
}

@end
