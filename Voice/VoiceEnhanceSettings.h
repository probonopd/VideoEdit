/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* How much is done to the voice. */
typedef NS_ENUM(NSInteger, VoiceEnhancePreset)
{
  VoiceEnhancePresetLight = 0,
  VoiceEnhancePresetMedium = 1,
  VoiceEnhancePresetStrong = 2
};

/* What is done to the voice, in this order. */
typedef NS_ENUM(NSInteger, VoiceEnhanceStage)
{
  VoiceEnhanceStageHighPass = 0,
  VoiceEnhanceStageNoiseReduction,
  VoiceEnhanceStageExpander,
  VoiceEnhanceStageLeveler,
  VoiceEnhanceStageCompressor,
  VoiceEnhanceStageDeEsser,
  VoiceEnhanceStageLoudness,
  VoiceEnhanceStageLimiter
};
extern const NSInteger VoiceEnhanceStageCount;

/* Which preset, and which of its stages are left out. Cannot be changed
 * once made, so it can be handed to a thread and kept in a cache. */
@interface VoiceEnhanceSettings : NSObject <NSCopying>

@property (nonatomic, readonly) VoiceEnhancePreset preset;

/* Medium, with everything on. */
+ (instancetype)defaultSettings;
+ (instancetype)settingsWithPreset:(VoiceEnhancePreset)preset;

- (BOOL)isStageOn:(VoiceEnhanceStage)stage;
/* Copies with one thing changed. */
- (VoiceEnhanceSettings *)settingsWithStage:(VoiceEnhanceStage)stage
                                         on:(BOOL)on;
- (VoiceEnhanceSettings *)settingsWithOtherPreset:(VoiceEnhancePreset)preset;

/* Strings and arrays only, for a file. Reading ignores the names of stages
 * it does not know, and gives nil for what are not settings. */
- (NSDictionary *)dictionaryRepresentation;
+ (instancetype)settingsWithDictionary:(NSDictionary *)dictionary;

/* The same for the same sound, and another one when these settings, or
 * what a new version of this code makes of them, sound different. Letters,
 * digits and hyphens, so it can be part of a file name. */
- (NSString *)identifier;

#pragma mark - Names

/* English texts, for the interface. They are also the keys to look up a
 * translation with; VoiceEnhanceTexts.strings lists all of them. */
+ (NSString *)titleOfPreset:(VoiceEnhancePreset)preset;
+ (NSString *)titleOfStage:(VoiceEnhanceStage)stage;
+ (NSString *)explanationOfStage:(VoiceEnhanceStage)stage;

@end
