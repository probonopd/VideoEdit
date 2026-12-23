/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMediaFeatures.h"

#import <framework/mlt.h>

#import "VEClipFilters.h"
#import "VEEffect.h"
#import "VEEffectCatalog.h"
#import "VEMLTRuntime.h"
#import "VETransitionModel.h"

@implementation VEMediaFeatures

/* Services are named as in the repository, with their kind in front. */
+ (BOOL)has:(NSString *)service
{
  VEMLTEnsureRuntime();
  mlt_repository repository = mlt_factory_repository();
  NSRange colon = [service rangeOfString: @":"];
  NSString *kind = [service substringToIndex: colon.location];
  const char *name =
    [[service substringFromIndex: NSMaxRange(colon)] UTF8String];
  mlt_properties all = [kind isEqualToString: @"filter"]
    ? mlt_repository_filters(repository)
    : [kind isEqualToString: @"transition"]
      ? mlt_repository_transitions(repository)
      : mlt_repository_producers(repository);
  return mlt_properties_exists(all, name);
}

+ (BOOL)hasAll:(NSArray<NSString *> *)services
{
  for (NSString *service in services)
    if (![self has: service])
      return NO;
  return YES;
}

/* Without these there is no film at all. */
+ (NSArray<NSString *> *)basicServices
{
  return @[ @"producer:loader", @"producer:color", @"transition:qtblend",
            @"transition:luma", @"transition:mix", @"filter:qtblend",
            @"filter:volume", @"filter:panner", @"filter:freeze",
            @"filter:avfilter.alimiter", @"producer:hold" ];
}

+ (NSArray<NSString *> *)servicesOfTransition:(NSString *)transitionID
{
  if ([VETransitionModel isMoveTransitionID: transitionID])
    return @[ @"transition:qtblend", @"transition:mix", @"filter:freeze",
              @"filter:avfilter.drawbox" ];
  NSMutableArray<NSString *> *services =
    [NSMutableArray arrayWithArray: @[ @"transition:luma",
                                       @"transition:mix" ]];
  /* What it takes on a track above the storyline. */
  if ([@[ VETransitionWipeLeft, VETransitionWipeRight ]
        containsObject: transitionID])
    [services addObject: @"filter:qtcrop"];
  if ([transitionID isEqualToString: VETransitionRandomDissolve])
    [services addObject: @"filter:shape"];
  if ([@[ VETransitionFadeToBlack, VETransitionFadeFromBlack,
          VETransitionFadeToWhite, VETransitionFadeFromWhite ]
        containsObject: transitionID])
    [services addObject: @"filter:avfilter.colorlevels"];
  return services;
}

/* Nil when the effect is not known. */
+ (NSString *)serviceOfEffect:(NSString *)effectID
{
  VEEffectDefinition *definition =
    [VEEffectCatalog definitionForEffectID: effectID];
  if (definition == nil)
    return nil;
  VEEffect *effect =
    [[VEEffectCatalog freshEffectWithID: effectID] autorelease];
  if (definition.needsFile)
    effect.filePath = @"/dev/null";   // any will do to learn the filter
  VEFilmFormat format = { 25.0, 1920, 1080, 1.0 };
  VEFilterSpec *filter = [VEClipFilters filterForEffect: effect
                                                 format: format error: NULL];
  return [@"filter:" stringByAppendingString: filter.service];
}

+ (NSString *)serviceOfAudioEffect:(VEAudioEffectType)type
{
  VEFilterSpec *filter = [VEClipFilters filterForAudioEffect:
    [[VEAudioEffect audioEffectWithType: type params: @{}] autorelease]];
  return [@"filter:" stringByAppendingString: filter.service];
}

+ (BOOL)canUseEffect:(NSString *)effectID
{
  NSString *service = [self serviceOfEffect: effectID];
  return service != nil && [self has: service];
}

+ (BOOL)canUseAudioEffect:(VEAudioEffectType)type
{
  return [self has: [self serviceOfAudioEffect: type]];
}

+ (BOOL)canUseTransition:(NSString *)transitionID
{
  return [self hasAll: [self servicesOfTransition: transitionID]];
}

+ (BOOL)canStabilize
{
  return [self has: @"filter:deshake"];
}

+ (BOOL)canChangeSpeed
{
  return [self has: @"producer:timewarp"];
}

+ (BOOL)canShowSubtitles
{
  return [self has: @"filter:avfilter.subtitles"];
}

+ (NSArray<NSString *> *)missingServices
{
  NSMutableArray<NSString *> *needed =
    [NSMutableArray arrayWithArray: [self basicServices]];
  [needed addObjectsFromArray:
    @[ @"filter:deshake", @"producer:timewarp", @"filter:avfilter.subtitles",
       @"filter:text", @"filter:watermark" ]];
  for (VEEffectDefinition *definition in [VEEffectCatalog allEffects])
    [needed addObject: [self serviceOfEffect: definition.effectID]];
  for (VEAudioEffectType type = VEAudioEffectTypeEQ;
       type <= VEAudioEffectTypeNormalize; type++)
    [needed addObject: [self serviceOfAudioEffect: type]];
  for (NSString *transitionID in [VETransitionModel offeredTransitionIDs])
    [needed addObjectsFromArray: [self servicesOfTransition: transitionID]];

  NSMutableArray<NSString *> *missing = [NSMutableArray array];
  for (NSString *service in needed)
    {
      NSString *name = [service substringFromIndex:
        NSMaxRange([service rangeOfString: @":"])];
      if (![self has: service] && ![missing containsObject: name])
        [missing addObject: name];
    }
  return missing;
}

@end
