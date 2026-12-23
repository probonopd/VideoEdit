/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentReaderPrivate.h"

#import "VEAudioEffect.h"
#import "VEDuckingEffect.h"
#import "VEEffect.h"
#import "VEInputEvents.h"
#import "VETransitionModel.h"

#include <math.h>

@implementation VEAgentReader (Clip)

+ (NSArray<NSDictionary *> *)clipMethods
{
  return @[
    @{ @"name": @"getClip",
       @"description":
         @"Everything about one clip: its place in the film and in its media, "
         @"speed, sound, title, effects with their values and ranges, "
         @"keyframes and transitions. An effect is named by its id and its "
         @"occurrence, a keyframe by property and time in the film.",
       @"inputSchema": VEAgentParameters (@{
         @"clip": VEAgentTextSchema (@"The id of the clip.") },
         @[ @"clip" ]) } ];
}

+ (NSDictionary *)answerForTransitionAtEdge:(VETransitionEdge)edge
                                     ofClip:(VEClip *)clip
                                 inTimeline:(VETimeline *)timeline
{
  VETransitionModel *transition = edge == VETransitionEdgeIn
    ? [timeline transitionBeforeClip: clip] : clip.transitionOut;
  if (transition == nil
      || [transition.transitionID isEqualToString: VETransitionCut])
    return nil;
  NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"id": transition.transitionID,
       @"duration": VEAgentTime (transition.durationSeconds) }];
  if ([timeline noteOnTransitionAtEdge: edge ofClip: clip] != nil)
    answer[@"plays"] = VEAgentTime (
      [timeline playedLengthOfTransitionAtEdge: edge ofClip: clip]);
  if (transition.borderWidth > 0.0)
    {
      answer[@"borderWidth"] = VEAgentValue (transition.borderWidth);
      answer[@"borderColor"] = transition.borderColorHex ?: @"";
    }
  return answer;
}

/* The numbers of an effect with what each may be. */
+ (NSArray *)valuesWithNames:(NSArray<NSString *> *)names
                     numbers:(NSDictionary<NSString *, NSDictionary *> *)numbers
                       value:(double (^)(NSString *name))value
{
  NSMutableArray *values = [NSMutableArray array];
  for (NSString *name in names)
    {
      NSMutableDictionary *entry =
        [NSMutableDictionary dictionaryWithDictionary: numbers[name] ?: @{}];
      entry[@"name"] = name;
      entry[@"value"] = VEAgentValue (value (name));
      [values addObject: entry];
    }
  return values;
}

+ (NSArray *)effectsOfClip:(VEClip *)clip
{
  NSCountedSet *seen = [NSCountedSet set];
  NSMutableArray *effects = [NSMutableArray array];
  for (VEEffect *effect in clip.effects)
    {
      [seen addObject: effect.effectID];
      NSDictionary *numbers = [self numbersOfEffect: effect.effectID];
      /* An effect of a plugin that is not installed has numbers that nobody
       * explains. */
      NSArray *names = [numbers count] > 0 ? [numbers allKeys]
        : [effect.params allKeys];
      NSMutableDictionary *entry = [NSMutableDictionary
        dictionaryWithDictionary: @{ @"id": effect.effectID,
          @"occurrence": @([seen countForObject: effect.effectID]),
          @"enabled": @(effect.enabled),
          @"values": [self valuesWithNames:
              [names sortedArrayUsingSelector: @selector (compare:)]
                                   numbers: numbers
                                     value: ^(NSString *name) {
            return [effect valueForParameterNamed: name]; }] }];
      if ([effect.filePath length] > 0)
        entry[@"file"] = [effect.filePath lastPathComponent];
      [effects addObject: entry];
    }
  return effects;
}

+ (NSArray *)audioEffectsOfClip:(VEClip *)clip
{
  NSCountedSet *seen = [NSCountedSet set];
  NSMutableArray *effects = [NSMutableArray array];
  for (VEAudioEffect *effect in clip.audioEffects)
    {
      NSString *effectID = [VEAudioEffect effectIDForType: effect.effectType];
      [seen addObject: effectID];
      [effects addObject: @{ @"id": effectID,
        @"occurrence": @([seen countForObject: effectID]),
        @"enabled": @(effect.enabled),
        @"values": [self valuesWithNames:
            [VEAudioEffect parameterNamesForType: effect.effectType]
                                 numbers:
            [self numbersOfAudioEffect: effect.effectType]
                                   value: ^(NSString *name) {
          return [effect valueForParameterNamed: name]; }] }];
    }
  return effects;
}

+ (NSDictionary *)keyframesOfClip:(VEClip *)clip
{
  NSMutableDictionary *answer = [NSMutableDictionary dictionary];
  for (NSString *property in VEAgentKeyframeProperties ())
    {
      VEKeyframes *keys = VEAgentKeyframesOfClip (clip, property);
      NSMutableArray *entries = [NSMutableArray array];
      for (NSNumber *time in [keys keyTimes])
        [entries addObject: @{
          @"time": VEAgentTime (clip.timelineStart + [time doubleValue]),
          @"value": VEAgentValue ([keys valueAtTime: [time doubleValue]]),
          @"style": VEAgentKeyframeStyleName (
            [keys styleAtTime: [time doubleValue]]) }];
      if ([entries count] > 0)
        answer[property] = entries;
    }
  return answer;
}

+ (NSDictionary *)titleOfClip:(VEClip *)clip
{
  /* The keys of the project file are the names here too, but for the words.
   * Any other text is a color or a word such as "left". */
  NSCharacterSet *no =
    [[NSCharacterSet characterSetWithCharactersInString:
      @"#abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"]
        invertedSet];
  NSMutableDictionary *title = [NSMutableDictionary dictionary];
  for (NSString *key in clip.titlePayload)
    {
      id value = clip.titlePayload[key];
      if (VEAgentIsBoolean (value))
        title[key] = value;
      else if ([value isKindOfClass: [NSNumber class]])
        title[key] = VEAgentValue ([value doubleValue]);
      else if (![value isKindOfClass: [NSString class]])
        continue;
      else if ([key isEqualToString: VETitleTextKey])
        title[@"filmText"] = value;
      else if ([key isEqualToString: VETitleFontNameKey])
        title[@"filmFont"] = value;
      else if ([value length] <= 20
               && [value rangeOfCharacterFromSet: no].location == NSNotFound)
        title[key] = value;
    }
  return title;
}

+ (id)getClip:(NSDictionary *)params document:(VideoDocument *)document
        error:(NSError **)error
{
  VEClip *clip = [self clipOfParams: params document: document error: error];
  if (clip == nil)
    return nil;
  VEProject *project = document.project;
  VETimeline *timeline = project.timeline;
  VETrack *track = [timeline trackContainingClipID: clip.uniqueID];
  VEMediaAsset *asset = clip.isTitleClip ? nil
    : [project assetWithID: clip.assetID];
  BOOL picture = track.mediaType == VETrackMediaTypeVideo;
  BOOL sound = asset != nil
    && (asset.mediaType == VEMediaTypeAudio || asset.hasAudio);

  NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"id": clip.uniqueID,
       @"kind": [self kindOfClip: clip inProject: project],
       @"track": @{ @"id": track.uniqueID,
                    @"name": [timeline nameForTrack: track],
                    @"kind": VEAgentTrackKindName (track.kind) },
       @"start": VEAgentTime (clip.timelineStart),
       @"end": VEAgentTime (clip.timelineEnd),
       @"effects": [self effectsOfClip: clip],
       @"audioEffects": [self audioEffectsOfClip: clip],
       @"keyframes": [self keyframesOfClip: clip] }];
  if (clip.isTitleClip && ![clip isGap])
    answer[@"title"] = [self titleOfClip: clip];
  if (asset != nil)
    {
      NSMutableDictionary *media = [NSMutableDictionary
        dictionaryWithDictionary: @{ @"id": asset.uniqueID,
          @"filmText": asset.name ?: @"",
          @"missing": asset.fileExists ? @NO : @YES }];
      if (asset.mediaType != VEMediaTypeImage)
        {
          media[@"length"] = VEAgentTime (asset.durationSeconds);
          answer[@"in"] = VEAgentTime (clip.sourceIn);
          if (!clip.isFrozen)
            {
              answer[@"out"] = VEAgentTime (clip.sourceOut);
              /* What is left of the media on both sides, in the film's
               * seconds: how far the clip can be made longer. */
              answer[@"canStartEarlierBy"] = VEAgentTime (MAX (0.0,
                clip.timelineStart - [clip earliestStartWithMediaLength:
                                             asset.durationSeconds]));
              answer[@"canEndLaterBy"] = VEAgentTime (MAX (0.0,
                [clip latestEndWithMediaLength: asset.durationSeconds]
                  - clip.timelineEnd));
              answer[@"speed"] = VEAgentValue (clip.speed);
              answer[@"reversed"] = @(clip.isReversed);
              answer[@"keepsPitch"] = @(clip.keepsPitch);
            }
        }
      if (asset.mediaType != VEMediaTypeAudio)
        {
          media[@"width"] = @(asset.width);
          media[@"height"] = @(asset.height);
        }
      if ([asset.fileURL path] != nil)
        media[@"clicksRecorded"] = @([[NSFileManager defaultManager]
          isReadableFileAtPath:
            [VEInputEvents pathForRecording: [asset.fileURL path]]]);
      answer[@"media"] = media;
      answer[@"frozen"] = @(clip.isFrozen);
    }
  if (picture)
    {
      answer[@"opacity"] = VEAgentValue (clip.opacity);
      answer[@"opacityFadeIn"] = VEAgentTime (clip.opacityFadeInDuration);
      answer[@"opacityFadeOut"] = VEAgentTime (clip.opacityFadeOutDuration);
      answer[@"fillsFrame"] = @(clip.fillsFrame);
      answer[@"flipHorizontal"] = @(clip.flipHorizontal);
      answer[@"flipVertical"] = @(clip.flipVertical);
      answer[@"rotationDegrees"] = VEAgentValue (clip.rotationDegrees);
      answer[@"blendMode"] = VEAgentBlendName (clip.blendMode);
      answer[@"motion"] = VEAgentMotionName (clip.autoMotionPreset);
      answer[@"stabilization"] = @(clip.stabilizationEnabled);
    }
  if (sound)
    {
      answer[@"muted"] = @(clip.muted);
      answer[@"volume"] = VEAgentValue (clip.volume);
      answer[@"audioGain"] = VEAgentValue (clip.audioGain);
      answer[@"fadeIn"] = VEAgentTime (clip.fadeInSeconds);
      answer[@"fadeOut"] = VEAgentTime (clip.fadeOutSeconds);
      answer[@"enhancesVoice"] = @(clip.enhancesVoice);
      if (clip.duckingEffect != nil)
        answer[@"ducking"] = @{ @"enabled": @(clip.duckingEffect.isEnabled),
          @"reduction": VEAgentValue (clip.duckingEffect.reduction),
          @"transitionDuration":
            VEAgentTime (clip.duckingEffect.transitionDuration) };
    }
  if ([clip.colorLabelHex length] > 0)
    answer[@"colorLabel"] = clip.colorLabelHex;

  /* The storyline keeps a transition with the clip before the cut. */
  NSMutableDictionary *transitions = [NSMutableDictionary dictionary];
  NSDictionary *begins = [self answerForTransitionAtEdge: VETransitionEdgeIn
    ofClip: clip inTimeline: timeline];
  NSDictionary *ends = [self answerForTransitionAtEdge: VETransitionEdgeOut
    ofClip: clip inTimeline: timeline];
  if (begins != nil)
    transitions[@"in"] = begins;
  if (ends != nil)
    transitions[@"out"] = ends;
  answer[@"transitions"] = transitions;
  return answer;
}

@end
