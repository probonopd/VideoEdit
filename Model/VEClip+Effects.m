/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip+Effects.h"

#import "VEAudioEffect.h"
#import "VEDuckingEffect.h"
#import "VEEffectCatalog.h"

@implementation VEClip (Effects)

#pragma mark - Effects

+ (BOOL)isLook:(NSString *)effectID
{
  VEEffectDefinition *definition =
    [VEEffectCatalog definitionForEffectID: effectID];
  return definition.category == VEEffectCategoryLook && !definition.needsFile;
}

+ (NSDictionary<NSString *, NSNumber *> *)
    startingValuesOfEffect:(NSString *)effectID inFrame:(NSSize)frame
{
  NSDictionary *values = @{
    @"brightness": @{ @"level": @1.2 },
    @"contrast": @{ @"level": @1.2 },
    @"saturation": @{ @"level": @1.4 },
    @"exposure": @{ @"stops": @0.5 },
    @"temperature": @{ @"kelvin": @5000.0 },
    @"grade": @{ @"gain-r": @1.15, @"gain-g": @1.15, @"gain-b": @1.15 },
    @"opacity": @{ @"opacity": @0.7 },
    @"blur": @{ @"radius": @8.0 },
    @"sharpen": @{ @"amount": @1.5 },
    @"crop": @{ @"left": @10.0, @"top": @10.0,
                @"right": @10.0, @"bottom": @10.0 },
    @"resize": @{ @"width": @(frame.width / 2.0),
                  @"height": @(frame.height / 2.0) }
  };
  return values[effectID];
}

- (VEEffect *)effectWithID:(NSString *)effectID
                occurrence:(NSUInteger)occurrence
{
  for (VEEffect *effect in self.effects)
    if ([effect.effectID isEqualToString: effectID] && --occurrence == 0)
      return effect;
  return nil;
}

- (VEAudioEffect *)audioEffectWithID:(NSString *)effectID
                          occurrence:(NSUInteger)occurrence
{
  for (VEAudioEffect *effect in self.audioEffects)
    if ([[VEAudioEffect effectIDForType: effect.effectType]
          isEqualToString: effectID] && --occurrence == 0)
      return effect;
  return nil;
}

- (NSUInteger)placeOfLook
{
  for (NSUInteger i = 0; i < [self.effects count]; i++)
    if ([VEClip isLook: self.effects[i].effectID])
      return i;
  return NSNotFound;
}

- (void)addEffectWithID:(NSString *)effectID
                 values:(NSDictionary<NSString *, NSNumber *> *)values
                   file:(NSString *)path
{
  VEEffect *effect =
    [[VEEffectCatalog freshEffectWithID: effectID] autorelease];
  if (effect == nil)
    [NSException raise: NSInvalidArgumentException
                format: @"There is no effect %@", effectID];
  for (NSString *name in values)
    [effect setNumber: [values[name] doubleValue] forParameterNamed: name];
  if (path != nil)
    effect.filePath = path;
  NSUInteger look = [VEClip isLook: effectID] ? [self placeOfLook]
                                              : NSNotFound;
  if (look == NSNotFound)
    [self.effects addObject: effect];
  else
    [self.effects replaceObjectAtIndex: look withObject: effect];
}

- (void)addAudioEffectWithID:(NSString *)effectID
                      values:(NSDictionary<NSString *, NSNumber *> *)values
{
  [self.audioEffects addObject: [[VEAudioEffect
    audioEffectWithType: [VEAudioEffect typeForEffectID: effectID]
                 params: values] autorelease]];
}

- (void)removeLook
{
  for (NSUInteger look = [self placeOfLook]; look != NSNotFound;
       look = [self placeOfLook])
    [self.effects removeObjectAtIndex: look];
}

- (void)cropLeft:(double)left top:(double)top
           right:(double)right bottom:(double)bottom
{
  NSDictionary *values = @{ @"left": @(left), @"top": @(top),
                            @"right": @(right), @"bottom": @(bottom) };
  VEEffect *there = [self effectWithID: @"crop" occurrence: 1];
  if (left + top + right + bottom <= 0.0)
    {
      if (there != nil)
        [self.effects removeObjectIdenticalTo: there];
      return;
    }
  if (there == nil)
    {
      [self addEffectWithID: @"crop" values: values file: nil];
      return;
    }
  there.enabled = YES;
  for (NSString *side in values)
    [there setNumber: [values[side] doubleValue] forParameterNamed: side];
}

#pragma mark - Keyframes

- (VEKeyframes *)keysOfKeyedProperty:(NSString *)property
{
  return [self valueForKey:
    [property stringByAppendingString: @"Keyframes"]];
}

/* Opacity and volume have a number of their own beside the keyframes, the
 * others are a key at the beginning. */
static BOOL HasOwnNumber(NSString *property)
{
  return [@[ @"opacity", @"volume" ] containsObject: property];
}

- (void)setValue:(double)value ofKeyedProperty:(NSString *)property
{
  [self removeKeyframesOfKeyedProperty: property];
  double asRecorded = [property isEqualToString: @"scale"] ? 1.0 : 0.0;
  if (HasOwnNumber(property))
    [self setValue: @(value) forKey: property];
  else if (value != asRecorded)
    [[self keysOfKeyedProperty: property] setValue: value atTime: 0.0];
}

- (void)setKeyframes:(NSArray<NSArray<NSNumber *> *> *)keyframes
               style:(VEKeyframeStyle)style
     ofKeyedProperty:(NSString *)property
{
  [self removeKeyframesOfKeyedProperty: property];
  VEKeyframes *keys = [self keysOfKeyedProperty: property];
  for (NSArray<NSNumber *> *keyframe in keyframes)
    [keys setValue: [keyframe[1] doubleValue]
            atTime: [keyframe[0] doubleValue]];
  [keys setStyleForAllKeys: style];
}

- (void)removeKeyframesOfKeyedProperty:(NSString *)property
{
  VEKeyframes *keys = [self keysOfKeyedProperty: property];
  for (NSNumber *time in [keys keyTimes])
    [keys removeValueAtTime: [time doubleValue]];
}

#pragma mark - Ducking

- (void)duckOthersBy:(double)reduction transition:(double)seconds
{
  self.duckingEffect = [[[VEDuckingEffect alloc]
    initWithReduction: reduction transitionDuration: seconds] autorelease];
}

- (void)stopDucking
{
  VEDuckingEffect *off = [[self.duckingEffect copy] autorelease];
  off.enabled = NO;
  self.duckingEffect = off;
}

@end
