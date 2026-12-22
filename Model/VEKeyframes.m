/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEKeyframes.h"

#import <math.h>

@implementation VEKeyframes
{
  /* kept sorted by time at all times; small N makes linear ops fine */
  NSMutableArray<NSNumber *> *_times;
  NSMutableArray<NSNumber *> *_values;
  NSMutableArray<NSNumber *> *_styles;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _times = [NSMutableArray new];
      _values = [NSMutableArray new];
      _styles = [NSMutableArray new];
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
  [_styles release];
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
  [_styles insertObject: @(VEKeyframeStyleLinear) atIndex: insert];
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
          switch ((VEKeyframeStyle) _styles[i - 1].integerValue)
            {
              case VEKeyframeStyleHold:
                return time < t2 ? v1 : v2;
              case VEKeyframeStyleSmooth:
                /* Sinusoidal in and out, the same curve MLT draws for
                 * the key type the engine writes, so the inspector and
                 * the picture agree. */
                f = 0.5 - 0.5 * cos(M_PI * f);
                break;
              case VEKeyframeStyleLinear:
                break;
            }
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
      [_styles removeObjectAtIndex: i];
    }
}

- (void)moveStartTo:(double)time
{
  if ([_times count] == 0 || time == 0.0)
    return;
  /* A curve that eases is described by both of its ends, so the key it
   * leaves from stays, before the start. */
  NSUInteger passed = 0;
  while (passed < [_times count] && _times[passed].doubleValue <= time)
    passed++;
  if (passed > 0 && passed < [_times count]
      && _times[passed - 1].doubleValue < time
      && _styles[passed - 1].integerValue == VEKeyframeStyleSmooth)
    {
      NSRange before = NSMakeRange(0, passed - 1);
      [_times removeObjectsInRange: before];
      [_values removeObjectsInRange: before];
      [_styles removeObjectsInRange: before];
    }
  else if (_times[0].doubleValue < time)
    {
      double value = [self valueAtTime: time];
      VEKeyframeStyle style = VEKeyframeStyleLinear;
      while ([_times count] > 0 && _times[0].doubleValue <= time)
        {
          style = (VEKeyframeStyle) _styles[0].integerValue;
          [_times removeObjectAtIndex: 0];
          [_values removeObjectAtIndex: 0];
          [_styles removeObjectAtIndex: 0];
        }
      [self setValue: value atTime: time];
      [self setStyle: style atTime: time];
    }
  for (NSUInteger i = 0; i < [_times count]; i++)
    _times[i] = @(_times[i].doubleValue - time);
}

- (NSArray<NSNumber *> *)keyTimes
{
  return [[_times copy] autorelease];
}

- (VEKeyframeStyle)styleAtTime:(double)time
{
  NSUInteger i = [self indexOfKeyAtTime: time];
  if (i == NSNotFound)
    return VEKeyframeStyleLinear;
  return (VEKeyframeStyle) _styles[i].integerValue;
}

- (void)setStyle:(VEKeyframeStyle)style atTime:(double)time
{
  NSUInteger i = [self indexOfKeyAtTime: time];
  if (i != NSNotFound)
    _styles[i] = @(style);
}

- (void)setStyleForAllKeys:(VEKeyframeStyle)style
{
  for (NSUInteger i = 0; i < [_styles count]; i++)
    _styles[i] = @(style);
}

static NSString *VEKeyframeStyleName(VEKeyframeStyle style)
{
  switch (style)
    {
      case VEKeyframeStyleSmooth: return @"smooth";
      case VEKeyframeStyleHold: return @"hold";
      case VEKeyframeStyleLinear: return nil;
    }
  return nil;
}

- (NSArray *)serializedRepresentation
{
  NSMutableArray *out = [NSMutableArray arrayWithCapacity: [_times count]];
  for (NSUInteger i = 0; i < [_times count]; i++)
    {
      /* A straight line writes nothing extra, so projects without
       * styles look the same as before. */
      NSString *style =
        VEKeyframeStyleName((VEKeyframeStyle) _styles[i].integerValue);
      if (style != nil)
        [out addObject: @{ @"time": _times[i], @"value": _values[i],
                           @"style": style }];
      else
        [out addObject: @{ @"time": _times[i], @"value": _values[i] }];
    }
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
      double time = [d[@"time"] doubleValue];
      [kf setValue:[d[@"value"] doubleValue] atTime: time];
      NSString *style = d[@"style"];
      if ([style isEqual: @"smooth"])
        [kf setStyle: VEKeyframeStyleSmooth atTime: time];
      else if ([style isEqual: @"hold"])
        [kf setStyle: VEKeyframeStyleHold atTime: time];
    }
  return kf;
}

- (id)copyWithZone:(NSZone *)zone
{
  /* The copy's own empty arrays from -init are let go before they are
   * replaced, or every copy leaks three of them. */
  VEKeyframes *copy = [[VEKeyframes allocWithZone: zone] init];
  [copy->_times release];
  [copy->_values release];
  [copy->_styles release];
  copy->_times = [_times mutableCopy];
  copy->_values = [_values mutableCopy];
  copy->_styles = [_styles mutableCopy];
  return copy;
}

@end
