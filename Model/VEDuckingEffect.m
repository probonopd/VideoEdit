/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEDuckingEffect.h"

@implementation VEDuckingEffect

+ (instancetype)duckingEffect
{
  VEDuckingEffect *e = [[self alloc] init];
  return e;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _enabled = NO;
      _reduction = 0.5;
      _transitionDuration = 0.3;
    }
  return self;
}

- (instancetype)initWithReduction:(double)reduction
                transitionDuration:(double)transitionDuration
{
  self = [self init];
  if (self != nil)
    {
      _enabled = YES;
      _reduction = reduction;
      _transitionDuration = transitionDuration;
    }
  return self;
}

- (id)copyWithZone:(NSZone *)zone
{
  VEDuckingEffect *copy = [[VEDuckingEffect allocWithZone: zone] init];
  copy->_enabled = _enabled;
  copy->_reduction = _reduction;
  copy->_transitionDuration = _transitionDuration;
  return copy;
}

- (NSDictionary *)serializedRepresentation
{
  return @{
    @"enabled": @(_enabled),
    @"reduction": @(_reduction),
    @"transitionDuration": @(_transitionDuration)
  };
}

+ (instancetype)duckingEffectWithSerializedRepresentation:(NSDictionary *)dict
{
  if (dict == nil)
    return nil;
  VEDuckingEffect *e = [[self alloc] init];
  /* A missing key keeps the -init default instead of silently turning
   * into 0, which would disable ducking in older projects. */
  if (dict[@"enabled"] != nil)
    e->_enabled = [dict[@"enabled"] boolValue];
  if (dict[@"reduction"] != nil)
    e->_reduction = [dict[@"reduction"] doubleValue];
  if (dict[@"transitionDuration"] != nil)
    e->_transitionDuration = [dict[@"transitionDuration"] doubleValue];
  return e;
}

- (BOOL)isEqual:(id)object
{
  if (self == object)
    return YES;
  if ([object isKindOfClass: [VEDuckingEffect class]] == NO)
    return NO;
  VEDuckingEffect *o = (VEDuckingEffect *) object;
  return _enabled == o->_enabled
         && fabs(_reduction - o->_reduction) < 1e-9
         && fabs(_transitionDuration - o->_transitionDuration) < 1e-9;
}

- (NSUInteger)hash
{
  return (NSUInteger)(_enabled ? 1 : 0)
         ^ (NSUInteger) llround(_reduction * 1000)
         ^ (NSUInteger) llround(_transitionDuration * 1000);
}

@end
