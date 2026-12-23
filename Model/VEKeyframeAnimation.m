/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEKeyframeAnimation.h"
#import "VEKeyframes.h"

@interface VEKeyframeAnimation ()
@property (nonatomic, strong) VEKeyframes *keyframes;
@end

@implementation VEKeyframeAnimation

- (instancetype)initWithPropertyName:(NSString *)name
{
  self = [super init];
  if (self != nil)
    {
      _propertyName = [name copy];
      _keyframes = [[VEKeyframes alloc] init];
      _keyframeModeEnabled = NO;
    }
  return self;
}

- (void)dealloc
{
  [_propertyName release];
  [_keyframes release];
  [super dealloc];
}

- (NSUInteger)count
{
  return _keyframes.count;
}

- (BOOL)hasKeyframes
{
  return !_keyframes.isEmpty;
}

- (void)addKeyframeAtTime:(double)time value:(double)value
{
  [_keyframes setValue: value atTime: time];
}

- (void)removeKeyframeAtTime:(double)time
{
  [_keyframes removeValueAtTime: time];
}

- (double)valueAtTime:(double)time
{
  return [_keyframes valueAtTime: time];
}

- (NSArray<NSNumber *> *)timesSorted
{
  return [_keyframes keyTimes];
}

- (void)clearAllKeyframes
{
  while (_keyframes.count > 0)
    {
      NSArray<NSNumber *> *times = [_keyframes keyTimes];
      [_keyframes removeValueAtTime: times[0].doubleValue];
    }
}

- (NSArray *)serializedRepresentation
{
  return [_keyframes serializedRepresentation];
}

+ (instancetype)animationWithSerializedRepresentation:(id)plist
                                          propertyName:(NSString *)name
{
  VEKeyframeAnimation *anim = [[self alloc] initWithPropertyName: name];
  if ([plist isKindOfClass: [NSArray class]])
    {
      VEKeyframes *kf = [VEKeyframes keyframesWithSerializedRepresentation: plist];
      anim.keyframes = kf;
      [kf release];
    }
  return anim;
}

- (id)copyWithZone:(NSZone *)zone
{
  VEKeyframeAnimation *copy = [[VEKeyframeAnimation allocWithZone: zone]
                               initWithPropertyName: _propertyName];
  copy.keyframeModeEnabled = _keyframeModeEnabled;
  copy.keyframes = [[_keyframes copyWithZone: zone] autorelease];
  return copy;
}

@end
