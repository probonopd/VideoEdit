/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VoiceEnhanceSettings.h"

const NSInteger VoiceEnhanceStageCount = 8;

/* To be raised with every change to the numbers or the order of the
 * stages: whoever keeps processed sound finds it by the identifier. */
static const int kSoundVersion = 2;

static NSString * const kPresetKey = @"preset";
static NSString * const kOffKey = @"off";

static NSString * const kPresetNames[] = { @"light", @"medium", @"strong" };
static NSString * const kStageNames[] = {
  @"high-pass", @"noise-reduction", @"expander", @"leveler", @"compressor",
  @"de-esser", @"loudness", @"limiter"
};

@implementation VoiceEnhanceSettings
{
  /* One bit for each stage that is left out. */
  unsigned _off;
}

- (instancetype)initWithPreset:(VoiceEnhancePreset)preset off:(unsigned)off
{
  self = [super init];
  if (self != nil)
    {
      if (preset < VoiceEnhancePresetLight || preset > VoiceEnhancePresetStrong)
        [NSException raise: NSInvalidArgumentException
                    format: @"There is no preset %ld", (long)preset];
      _preset = preset;
      _off = off;
    }
  return self;
}

+ (instancetype)settingsWithPreset:(VoiceEnhancePreset)preset
{
  return [[[self alloc] initWithPreset: preset off: 0] autorelease];
}

+ (instancetype)defaultSettings
{
  return [self settingsWithPreset: VoiceEnhancePresetMedium];
}

- (id)copyWithZone:(NSZone *)zone
{
  (void)zone;
  return [self retain];
}

- (BOOL)isEqual:(id)other
{
  return [other isKindOfClass: [VoiceEnhanceSettings class]]
    && ((VoiceEnhanceSettings *)other)->_preset == _preset
    && ((VoiceEnhanceSettings *)other)->_off == _off;
}

- (NSUInteger)hash
{
  return (NSUInteger)_preset * 256 + _off;
}

- (BOOL)isStageOn:(VoiceEnhanceStage)stage
{
  return (_off & (1u << stage)) == 0;
}

- (VoiceEnhanceSettings *)settingsWithStage:(VoiceEnhanceStage)stage
                                         on:(BOOL)on
{
  if (stage < 0 || stage >= VoiceEnhanceStageCount)
    [NSException raise: NSInvalidArgumentException
                format: @"There is no stage %ld", (long)stage];
  unsigned off = on ? _off & ~(1u << stage) : _off | (1u << stage);
  return [[[VoiceEnhanceSettings alloc] initWithPreset: _preset off: off]
           autorelease];
}

- (VoiceEnhanceSettings *)settingsWithOtherPreset:(VoiceEnhancePreset)preset
{
  return [[[VoiceEnhanceSettings alloc] initWithPreset: preset off: _off]
           autorelease];
}

- (NSDictionary *)dictionaryRepresentation
{
  NSMutableArray<NSString *> *off = [NSMutableArray array];
  for (NSInteger stage = 0; stage < VoiceEnhanceStageCount; stage++)
    if (![self isStageOn: stage])
      [off addObject: kStageNames[stage]];
  return @{ kPresetKey: kPresetNames[_preset], kOffKey: off };
}

+ (instancetype)settingsWithDictionary:(NSDictionary *)dictionary
{
  if (![dictionary isKindOfClass: [NSDictionary class]])
    return nil;
  NSInteger preset = VoiceEnhancePresetLight;
  while (preset <= VoiceEnhancePresetStrong
         && ![kPresetNames[preset] isEqual: dictionary[kPresetKey]])
    preset++;
  if (preset > VoiceEnhancePresetStrong)
    return nil;
  unsigned off = 0;
  NSArray *names = dictionary[kOffKey];
  if ([names isKindOfClass: [NSArray class]])
    for (NSInteger stage = 0; stage < VoiceEnhanceStageCount; stage++)
      if ([names containsObject: kStageNames[stage]])
        off |= 1u << stage;
  return [[[self alloc] initWithPreset: preset off: off] autorelease];
}

- (NSString *)identifier
{
  return [NSString stringWithFormat: @"v%d-%@-%02x", kSoundVersion,
                   kPresetNames[_preset], _off];
}

#pragma mark - Names

+ (NSString *)titleOfPreset:(VoiceEnhancePreset)preset
{
  switch (preset)
    {
    case VoiceEnhancePresetLight: return @"Light";
    case VoiceEnhancePresetMedium: return @"Medium";
    case VoiceEnhancePresetStrong: return @"Strong";
    }
  return nil;
}

+ (NSString *)titleOfStage:(VoiceEnhanceStage)stage
{
  switch (stage)
    {
    case VoiceEnhanceStageHighPass: return @"High-Pass Filter";
    case VoiceEnhanceStageNoiseReduction: return @"Noise Reduction";
    case VoiceEnhanceStageExpander: return @"Expander";
    case VoiceEnhanceStageLeveler: return @"Leveler";
    case VoiceEnhanceStageCompressor: return @"Compressor";
    case VoiceEnhanceStageDeEsser: return @"De-Esser";
    case VoiceEnhanceStageLoudness: return @"Loudness";
    case VoiceEnhanceStageLimiter: return @"Limiter";
    }
  return nil;
}

+ (NSString *)explanationOfStage:(VoiceEnhanceStage)stage
{
  switch (stage)
    {
    case VoiceEnhanceStageHighPass:
      return @"Removes what is lower than any voice: rumble, footsteps and wind on the microphone";
    case VoiceEnhanceStageNoiseReduction:
      return @"Takes out what does not sound like speech, such as hiss, hum, fans and much of the noise of a keyboard. Switch it off when there is music in the recording.";
    case VoiceEnhanceStageExpander:
      return @"Makes the pauses between the words quieter still, so that the remaining noise does not come up while nobody speaks";
    case VoiceEnhanceStageLeveler:
      return @"Evens out slow changes, for a speaker who moves away from the microphone or gets quieter towards the end";
    case VoiceEnhanceStageCompressor:
      return @"Reduces the difference between loud and quiet words, so that every word is understood at a low volume";
    case VoiceEnhanceStageDeEsser:
      return @"Tames sharp S and T sounds, which a compressor makes stand out";
    case VoiceEnhanceStageLoudness:
      return @"Measures the whole recording and brings it to -16 LUFS, the usual loudness of speech on the web and in podcasts";
    case VoiceEnhanceStageLimiter:
      return @"Holds back the highest peaks so that nothing distorts";
    }
  return nil;
}

@end
