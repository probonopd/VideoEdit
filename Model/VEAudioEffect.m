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
      if (dict[@"enabled"] != nil)
        e.enabled = [dict[@"enabled"] boolValue];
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

/* The effect itself and then its numbers, each with its name in the
 * project file, what it is called and what it does. */
+ (NSArray<NSArray<NSString *> *> *)descriptionOfType:(VEAudioEffectType)type
{
  switch (type)
    {
      case VEAudioEffectTypeEQ:
        return @[
          @[ @"", @"Gain",
             (@"Makes the whole sound louder or quieter before the effects "
              @"that follow it.") ],
          @[ @"gain", @"Gain",
             (@"The change of the level in decibels: 0 dB leaves it, +6 dB "
              @"is twice the amplitude.") ] ];
      case VEAudioEffectTypeCompressor:
        return @[
          @[ @"", @"Compressor",
             (@"Turns loud passages down, so that loud and quiet ones lie "
              @"closer together. Use it on voices that whisper and shout.") ],
          @[ @"threshold", @"Threshold",
             (@"The level in decibels above which the compressor turns the "
              @"sound down.") ],
          @[ @"ratio", @"Ratio",
             (@"How strongly it is turned down: at 4:1, 4 dB above the "
              @"threshold become 1 dB.") ],
          @[ @"attack", @"Attack",
             (@"How many milliseconds the compressor takes to turn a loud "
              @"sound down. A longer attack lets the beginning of words and "
              @"drums through.") ],
          @[ @"release", @"Release",
             (@"How many milliseconds it takes until the level is back after "
              @"a loud sound. A very short release is heard as pumping.") ] ];
      case VEAudioEffectTypeReverb:
        return @[
          @[ @"", @"Reverb",
             (@"Adds the echo of a room. It makes a dry recording sound as "
              @"if it was made in a hall.") ],
          @[ @"roomSize", @"Room Size",
             (@"The size of the room: the larger it is, the longer the "
              @"reverb lasts.") ],
          @[ @"damping", @"Damping",
             (@"How much the walls swallow high frequencies. More damping "
              @"sounds softer and darker.") ],
          @[ @"wetDry", @"Wet/Dry Mix",
             (@"How loud the reverb (wet) is against the original sound "
              @"(dry).") ] ];
      case VEAudioEffectTypeNoiseReduction:
        return @[
          @[ @"", @"Noise Gate",
             (@"Turns the sound down while it is quieter than -35 dB, which "
              @"removes hiss and hum in pauses. It does not take noise out "
              @"of speech.") ],
          @[ @"strength", @"Range",
             (@"How far the gate turns the sound down while it is closed: "
              @"100 percent is 30 dB.") ] ];
      case VEAudioEffectTypeNormalize:
        return @[
          @[ @"", @"Loudness Normalization",
             (@"Brings the clip to a target loudness as measured by EBU "
              @"R128, so that music and voices from different sources fit "
              @"together.") ],
          @[ @"target", @"Target Loudness",
             (@"The loudness to reach, in LUFS: -23 is the standard for "
              @"European television, -14 is usual for web video.") ] ];
    }
  return nil;
}

+ (NSArray<NSString *> *)descriptionOf:(NSString *)name
                                ofType:(VEAudioEffectType)type
{
  for (NSArray<NSString *> *row in [self descriptionOfType: type])
    if ([row[0] isEqualToString: name])
      return row;
  [NSException raise: NSInvalidArgumentException
              format: @"No parameter %@ in sound effect %d", name, (int)type];
  return nil;
}

+ (NSString *)humanLabelForType:(VEAudioEffectType)type
{
  return [self descriptionOf: @"" ofType: type][1];
}

+ (NSString *)helpTextForType:(VEAudioEffectType)type
{
  return [self descriptionOf: @"" ofType: type][2];
}

+ (NSArray<NSString *> *)parameterNamesForType:(VEAudioEffectType)type
{
  NSMutableArray<NSString *> *names = [NSMutableArray array];
  for (NSArray<NSString *> *row in [self descriptionOfType: type])
    if ([row[0] length] > 0)
      [names addObject: row[0]];
  return names;
}

+ (NSString *)labelForParameter:(NSString *)name
                         ofType:(VEAudioEffectType)type
{
  return [self descriptionOf: name ofType: type][1];
}

+ (NSArray<NSNumber *> *)rangeOfParameter:(NSString *)name
                                   ofType:(VEAudioEffectType)type
{
  NSDictionary *ranges = @{
    @"eq": @{ @"gain": @[ @-12, @12, @0 ] },
    @"compressor": @{ @"threshold": @[ @-60, @0, @-20 ],
                      @"ratio": @[ @1, @20, @4 ],
                      @"attack": @[ @1, @200, @10 ],
                      @"release": @[ @10, @1000, @100 ] },
    @"reverb": @{ @"roomSize": @[ @0, @1, @0.5 ],
                  @"damping": @[ @0, @1, @0.5 ],
                  @"wetDry": @[ @0, @1, @0.3 ] },
    @"noisered": @{ @"strength": @[ @0, @1, @0.5 ] },
    /* Broadcast loudness is what most material is mastered to. */
    @"normalize": @{ @"target": @[ @-40, @-6, @-23 ] }
  };
  NSArray<NSNumber *> *range = ranges[[self effectIDForType: type]][name];
  if (range == nil)
    [NSException raise: NSInvalidArgumentException
                format: @"No parameter %@ in sound effect %d", name,
                        (int)type];
  return range;
}

+ (NSString *)helpTextForParameter:(NSString *)name
                            ofType:(VEAudioEffectType)type
{
  return [self descriptionOf: name ofType: type][2];
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _effectType = VEAudioEffectTypeEQ;
      self.params = [NSMutableDictionary dictionary];
      _enabled = YES;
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
  NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithDictionary: @{
    @"effect-id": [VEAudioEffect effectIDForType: _effectType],
    @"params": _params != nil ? [[_params copy] autorelease] : @{}
  }];
  if (!_enabled)
    dict[@"enabled"] = @NO;
  return dict;
}

- (id)copyWithZone:(NSZone *)zone
{
  VEAudioEffect *copy = [[VEAudioEffect allocWithZone: zone] init];
  copy.effectType = _effectType;
  copy.enabled = _enabled;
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
         && [_params isEqual: o->_params]
         && _enabled == o->_enabled;
}

@end
