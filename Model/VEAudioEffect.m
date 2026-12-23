/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAudioEffect.h"

@implementation VEAudioEffect

+ (instancetype)audioEffectWithType:(VEAudioEffectType)type
                             params:(NSDictionary<NSString *, NSNumber *> *)params
{
  VEAudioEffect *e = [[self alloc] init];
  e.effectType = type;
  if (params != nil)
    e.params = [[params mutableCopy] autorelease];
  return e;
}

+ (instancetype)audioEffectWithSerializedRepresentation:(NSDictionary *)dict
{
  VEAudioEffect *e = [[self alloc] init];
  if (dict != nil)
    {
      NSString *eid = dict[@"effect-id"];
      VEAudioEffectType t = [self typeForEffectID:eid];
      e.effectType = t;
      NSDictionary *p = dict[@"params"];
      if (p != nil)
        {
          NSMutableDictionary *clean = [NSMutableDictionary dictionary];
          for (id key in p)
            clean[[key description]] = p[key];
          e.params = clean;
        }
    }
  return e;
}

+ (NSString *)effectIDForType:(VEAudioEffectType)type
{
  switch (type)
    {
      case VEAudioEffectTypeEQ: return @"eq";
      case VEAudioEffectTypeCompressor: return @"compressor";
      case VEAudioEffectTypeReverb: return @"reverb";
      case VEAudioEffectTypeNoiseReduction: return @"noisered";
      case VEAudioEffectTypeNormalize: return @"normalize";
    }
  return @"";
}

+ (VEAudioEffectType)typeForEffectID:(NSString *)effectID
{
  if ([effectID isEqualToString: @"eq"])
    return VEAudioEffectTypeEQ;
  if ([effectID isEqualToString: @"compressor"])
    return VEAudioEffectTypeCompressor;
  if ([effectID isEqualToString: @"reverb"])
    return VEAudioEffectTypeReverb;
  if ([effectID isEqualToString: @"noisered"])
    return VEAudioEffectTypeNoiseReduction;
  if ([effectID isEqualToString: @"normalize"])
    return VEAudioEffectTypeNormalize;
  return VEAudioEffectTypeEQ;
}

+ (NSString *)humanLabelForType:(VEAudioEffectType)type
{
  switch (type)
    {
      case VEAudioEffectTypeEQ: return @"EQ";
      case VEAudioEffectTypeCompressor: return @"Compressor";
      case VEAudioEffectTypeReverb: return @"Reverb";
      case VEAudioEffectTypeNoiseReduction: return @"Noise Reduction";
      case VEAudioEffectTypeNormalize: return @"Normalize";
    }
  return @"";
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _effectType = VEAudioEffectTypeEQ;
      self.params = [NSMutableDictionary dictionary];
    }
  return self;
}

- (void)dealloc
{
  [_params release];
  [super dealloc];
}

- (double)valueForParameterNamed:(NSString *)name
{
  return [_params[name] doubleValue];
}

- (void)setNumber:(double)value forParameterNamed:(NSString *)name
{
  if (_params == nil)
    self.params = [NSMutableDictionary dictionary];
  _params[name] = @(value);
}

- (NSDictionary *)serializedRepresentation
{
  /* A copy: the parameters are changed in place, and what was saved, or
   * kept for undo, must not change with them. */
  return @{
    @"effect-id": [VEAudioEffect effectIDForType: _effectType],
    @"params": _params != nil ? [[_params copy] autorelease] : @{}
  };
}

- (id)copyWithZone:(NSZone *)zone
{
  VEAudioEffect *copy = [[VEAudioEffect allocWithZone: zone] init];
  copy.effectType = _effectType;
  copy.params = [[_params mutableCopy] autorelease];
  return copy;
}

- (NSUInteger)hash
{
  return (NSUInteger)_effectType ^ [_params hash];
}

- (BOOL)isEqual:(id)object
{
  if (self == object)
    return YES;
  if ([object isKindOfClass: [VEAudioEffect class]] == NO)
    return NO;
  VEAudioEffect *o = object;
  return _effectType == o->_effectType
         && [_params isEqual: o->_params];
}

@end
