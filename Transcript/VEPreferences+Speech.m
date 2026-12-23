/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEPreferences+Speech.h"

static NSString * const kRecognizesKey = @"VERecognizesRecordings";
static NSString * const kModelKey = @"VESpeechModel";
static NSString * const kLanguageKey = @"VESpeechLanguage";

@implementation VEPreferences (Speech)

+ (void)resetSpeechAsWell
{
  [self addKeysToReset: @[ kRecognizesKey, kModelKey, kLanguageKey ]];
}

- (BOOL)recognizesRecordings
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  return [defaults objectForKey: kRecognizesKey] == nil
    || [defaults boolForKey: kRecognizesKey];
}

- (void)setRecognizesRecordings:(BOOL)recognizes
{
  [[NSUserDefaults standardUserDefaults] setBool: recognizes
                                          forKey: kRecognizesKey];
}

- (void)setSpeechText:(NSString *)text forKey:(NSString *)key
{
  if ([text length] > 0)
    [[NSUserDefaults standardUserDefaults] setObject: text forKey: key];
  else
    [[NSUserDefaults standardUserDefaults] removeObjectForKey: key];
}

- (NSString *)speechModelID
{
  return [[NSUserDefaults standardUserDefaults] stringForKey: kModelKey];
}

- (void)setSpeechModelID:(NSString *)modelID
{
  [self setSpeechText: modelID forKey: kModelKey];
}

- (NSString *)speechLanguage
{
  return [[NSUserDefaults standardUserDefaults] stringForKey: kLanguageKey];
}

- (void)setSpeechLanguage:(NSString *)language
{
  [self setSpeechText: language forKey: kLanguageKey];
}

@end
