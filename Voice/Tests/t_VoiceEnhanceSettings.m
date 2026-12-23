/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "Testing.h"
#import "VoiceEnhanceSettings.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  VoiceEnhanceSettings *plain = [VoiceEnhanceSettings defaultSettings];
  PASS(plain.preset == VoiceEnhancePresetMedium, "the default is Medium");
  BOOL all = YES;
  for (NSInteger stage = 0; stage < VoiceEnhanceStageCount; stage++)
    all = all && [plain isStageOn: stage];
  PASS(all, "every stage is on at first");

  VoiceEnhanceSettings *changed =
    [[plain settingsWithStage: VoiceEnhanceStageDeEsser on: NO]
      settingsWithOtherPreset: VoiceEnhancePresetStrong];
  PASS(![changed isStageOn: VoiceEnhanceStageDeEsser]
       && [changed isStageOn: VoiceEnhanceStageLeveler]
       && changed.preset == VoiceEnhancePresetStrong,
       "a stage stays off when the preset changes");
  PASS([plain isStageOn: VoiceEnhanceStageDeEsser],
       "the settings it was made from stay as they are");

  VoiceEnhanceSettings *read = [VoiceEnhanceSettings
    settingsWithDictionary: [changed dictionaryRepresentation]];
  PASS_EQUAL(read, changed, "settings survive being written and read");
  PASS_EQUAL([read identifier], [changed identifier],
             "and keep their identifier");
  PASS_EQUAL([changed settingsWithStage: VoiceEnhanceStageDeEsser on: YES],
             [VoiceEnhanceSettings settingsWithPreset: VoiceEnhancePresetStrong],
             "switching a stage off and on changes nothing");

  NSMutableSet *identifiers = [NSMutableSet set];
  NSCharacterSet *odd = [[NSCharacterSet characterSetWithCharactersInString:
    @"abcdefghijklmnopqrstuvwxyz0123456789-"] invertedSet];
  BOOL usable = YES;
  for (NSInteger preset = 0; preset < 3; preset++)
    {
      VoiceEnhanceSettings *settings =
        [VoiceEnhanceSettings settingsWithPreset: preset];
      [identifiers addObject: [settings identifier]];
      for (NSInteger stage = 0; stage < VoiceEnhanceStageCount; stage++)
        [identifiers addObject:
          [[settings settingsWithStage: stage on: NO] identifier]];
      usable = usable && [[settings identifier]
        rangeOfCharacterFromSet: odd].location == NSNotFound;
    }
  PASS([identifiers count] == 27, "different settings have different identifiers");
  PASS(usable, "an identifier can be part of a file name");

  PASS([VoiceEnhanceSettings settingsWithDictionary: nil] == nil
       && [VoiceEnhanceSettings settingsWithDictionary: @{}] == nil
       && [VoiceEnhanceSettings settingsWithDictionary: (id)@[]] == nil
       && [VoiceEnhanceSettings settingsWithDictionary:
             @{ @"preset": @"loud" }] == nil,
       "what are not settings are not read as some");
  PASS_EQUAL(([VoiceEnhanceSettings settingsWithDictionary:
                @{ @"preset": @"medium", @"off": @[ @"echo" ] }]), plain,
             "a stage of a later version is ignored");

  NSDictionary *texts = [NSDictionary dictionaryWithContentsOfFile:
    @"../VoiceEnhanceTexts.strings"];
  BOOL complete = [texts count] > 0;
  for (NSInteger preset = 0; preset < 3; preset++)
    complete = complete
      && texts[[VoiceEnhanceSettings titleOfPreset: preset]] != nil;
  for (NSInteger stage = 0; stage < VoiceEnhanceStageCount; stage++)
    complete = complete
      && texts[[VoiceEnhanceSettings titleOfStage: stage]] != nil
      && texts[[VoiceEnhanceSettings explanationOfStage: stage]] != nil;
  PASS(complete, "the list of texts to translate has all names");

  [pool release];
  return 0;
}
