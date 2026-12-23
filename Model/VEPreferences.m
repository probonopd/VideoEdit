/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEPreferences.h"

static NSString * const kWidthKey = @"VEDefaultWidth";
static NSString * const kHeightKey = @"VEDefaultHeight";
static NSString * const kFPSKey = @"VEDefaultFPS";
static NSString * const kProxyModeKey = @"VEDefaultProxyMode";
static NSString * const kRecoveryDelayKey = @"VERecoveryDelay";
static NSString * const kTimelineTextSizeKey = @"VETimelineTextSize";
static NSString * const kHighContrastKey = @"VEHighContrast";
static NSString * const kAgentControlKey = @"VEAgentControlAllowed";
static NSString * const kAgentPicturesKey = @"VEAgentPicturesAllowed";

static NSString * const kRecognizesKey = @"VERecognizesRecordings";
static NSString * const kSpeechModelKey = @"VESpeechModel";
static NSString * const kSpeechLanguageKey = @"VESpeechLanguage";

NSString * const VEPreferencesDidChangeNotification =
  @"VEPreferencesDidChangeNotification";

/* Below this the text on a clip cannot be read, above it no longer fits
 * on the tallest track. */
static const double kMinTextSize = 8.0;
static const double kMaxTextSize = 18.0;

@implementation VEPreferences

+ (instancetype)sharedPreferences
{
  static VEPreferences *shared = nil;
  if (shared == nil)
    shared = [[VEPreferences alloc] init];
  return shared;
}

- (NSUserDefaults *)defaults
{
  return [NSUserDefaults standardUserDefaults];
}

- (int)defaultWidth
{
  NSInteger width = [[self defaults] integerForKey: kWidthKey];
  return width > 0 ? (int) width : 1920;
}

- (void)setDefaultWidth:(int)width
{
  if (width <= 0)
    return;
  [[self defaults] setInteger: width forKey: kWidthKey];
}

- (int)defaultHeight
{
  NSInteger height = [[self defaults] integerForKey: kHeightKey];
  return height > 0 ? (int) height : 1080;
}

- (void)setDefaultHeight:(int)height
{
  if (height <= 0)
    return;
  [[self defaults] setInteger: height forKey: kHeightKey];
}

- (double)defaultFPS
{
  double fps = [[self defaults] doubleForKey: kFPSKey];
  return fps > 0.0 ? fps : 30.0;
}

- (void)setDefaultFPS:(double)fps
{
  if (fps <= 0.0)
    return;
  [[self defaults] setDouble: fps forKey: kFPSKey];
}

- (VEProxyMode)proxyMode
{
  if ([[self defaults] objectForKey: kProxyModeKey] == nil)
    return VEProxyModeAutomatic;
  return (VEProxyMode) [[self defaults] integerForKey: kProxyModeKey];
}

- (void)setProxyMode:(VEProxyMode)mode
{
  [[self defaults] setInteger: mode forKey: kProxyModeKey];
}

- (NSTimeInterval)recoveryDelay
{
  double delay = [[self defaults] doubleForKey: kRecoveryDelayKey];
  return delay > 0.0 ? delay : 2.0;
}

- (void)setRecoveryDelay:(NSTimeInterval)delay
{
  if (delay <= 0.0)
    return;
  [[self defaults] setDouble: delay forKey: kRecoveryDelayKey];
}

- (double)timelineTextSize
{
  double size = [[self defaults] doubleForKey: kTimelineTextSizeKey];
  return size > 0.0 ? size : 9.0;
}

- (void)setTimelineTextSize:(double)size
{
  if (size < kMinTextSize || size > kMaxTextSize)
    return;
  [[self defaults] setDouble: size forKey: kTimelineTextSizeKey];
  [self announceChange];
}

- (BOOL)highContrast
{
  return [[self defaults] boolForKey: kHighContrastKey];
}

- (void)setHighContrast:(BOOL)highContrast
{
  [[self defaults] setBool: highContrast forKey: kHighContrastKey];
  [self announceChange];
}

- (BOOL)agentControlAllowed
{
  return [[self defaults] boolForKey: kAgentControlKey];
}

- (void)setAgentControlAllowed:(BOOL)allowed
{
  [[self defaults] setBool: allowed forKey: kAgentControlKey];
}

- (BOOL)agentPicturesAllowed
{
  return [[self defaults] boolForKey: kAgentPicturesKey];
}

- (void)setAgentPicturesAllowed:(BOOL)allowed
{
  [[self defaults] setBool: allowed forKey: kAgentPicturesKey];
}

- (BOOL)recognizesRecordings
{
  return [[self defaults] objectForKey: kRecognizesKey] == nil
    || [[self defaults] boolForKey: kRecognizesKey];
}

- (void)setRecognizesRecordings:(BOOL)recognizes
{
  [[self defaults] setBool: recognizes forKey: kRecognizesKey];
}

- (void)setText:(NSString *)text forKey:(NSString *)key
{
  if ([text length] > 0)
    [[self defaults] setObject: text forKey: key];
  else
    [[self defaults] removeObjectForKey: key];
}

- (NSString *)speechModelID
{
  return [[self defaults] stringForKey: kSpeechModelKey];
}

- (void)setSpeechModelID:(NSString *)modelID
{
  [self setText: modelID forKey: kSpeechModelKey];
}

- (NSString *)speechLanguage
{
  return [[self defaults] stringForKey: kSpeechLanguageKey];
}

- (void)setSpeechLanguage:(NSString *)language
{
  [self setText: language forKey: kSpeechLanguageKey];
}

- (void)announceChange
{
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VEPreferencesDidChangeNotification object: self];
}

- (VEProjectSettings *)settingsForNewProject
{
  VEProjectSettings *settings =
    [[VEProjectSettings defaultSettings] autorelease];
  settings.width = [self defaultWidth];
  settings.height = [self defaultHeight];
  settings.fps = [self defaultFPS];
  settings.proxyMode = [self proxyMode];
  return settings;
}

- (void)resetToDefaults
{
  for (NSString *key in @[ kWidthKey, kHeightKey, kFPSKey, kProxyModeKey,
                           kRecoveryDelayKey, kTimelineTextSizeKey,
                           kHighContrastKey, kAgentControlKey,
                           kAgentPicturesKey, kRecognizesKey,
                           kSpeechModelKey, kSpeechLanguageKey ])
    [[self defaults] removeObjectForKey: key];
  [self announceChange];
}

@end
