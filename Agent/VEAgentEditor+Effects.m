/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor+Operations.h"

#import "VEAgentNames.h"
#import "VEAgentSupport.h"
#import "VEAudioEffect.h"
#import "VEClip+Effects.h"
#import "VEEffectCatalog.h"
#import "VEMediaFeatures.h"
#import "VEProject+Clips.h"

@implementation VEAgentEditor (Effects)

#pragma mark - Which effect

+ (NSArray<NSString *> *)audioEffectIDs
{
  NSMutableArray<NSString *> *ids = [NSMutableArray array];
  for (VEAudioEffectType type = VEAudioEffectTypeEQ;
       type <= VEAudioEffectTypeNormalize; type++)
    [ids addObject: [VEAudioEffect effectIDForType: type]];
  return ids;
}

+ (NSArray<NSString *> *)looks
{
  NSMutableArray<NSString *> *ids = [NSMutableArray array];
  for (VEEffectDefinition *effect in [VEEffectCatalog allEffects])
    if ([VEClip isLook: effect.effectID])
      [ids addObject: effect.effectID];
  return ids;
}

+ (BOOL)isSound:(NSString *)effectID
{
  return [[self audioEffectIDs] containsObject: effectID];
}

/* What can be added; asked for each time, as a plugin may have come. */
+ (BOOL)checkEffect:(NSString *)effectID error:(NSError **)error
{
  BOOL sound = [self isSound: effectID];
  if (!sound && ![VEEffectCatalog containsEffectWithID: effectID])
    VERefuse(@"There is no effect \"%@\". There are %@ for the picture and %@ "
             @"for the sound.", effectID,
             [[[VEEffectCatalog allEffects] valueForKey: @"effectID"]
               componentsJoinedByString: @", "],
             [[self audioEffectIDs] componentsJoinedByString: @", "]);
  if ([effectID isEqualToString: @"lut"])
    VERefuse(@"A LUT is a file that only the user can choose, in the Clip "
             @"menu or the inspector. Use applyLook or \"grade\" instead.");
  if (sound ? ![VEMediaFeatures canUseAudioEffect:
                  [VEAudioEffect typeForEffectID: effectID]]
            : ![VEMediaFeatures canUseEffect: effectID])
    VERefuse(@"This system has no filter for \"%@\".", effectID);
  return YES;
}

+ (NSArray<VEClip *> *)clipsOfStep:(VEAgentStep *)step
                         forEffect:(NSString *)effectID
                             error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil)
    return nil;
  BOOL right = [self isSound: effectID]
    ? [step checkSound: clips error: error]
    : [step checkPicture: clips error: error];
  return right ? clips : nil;
}

/* The least, the most and the first value of each number. */
+ (NSDictionary<NSString *, NSArray<NSNumber *> *> *)
    rangesOfEffect:(NSString *)effectID
{
  NSMutableDictionary *ranges = [NSMutableDictionary dictionary];
  if ([self isSound: effectID])
    {
      VEAudioEffectType type = [VEAudioEffect typeForEffectID: effectID];
      for (NSString *name in [VEAudioEffect parameterNamesForType: type])
        ranges[name] = [VEAudioEffect rangeOfParameter: name ofType: type];
    }
  else
    for (VEEffectParameterSpec *spec in
           [VEEffectCatalog definitionForEffectID: effectID].parameters)
      ranges[spec.name] = @[ @(spec.minimumValue), @(spec.maximumValue),
                             @(spec.defaultValue) ];
  return ranges;
}

/* Each number has to belong to the effect and to be in its range. */
+ (BOOL)checkValues:(NSDictionary<NSString *, NSNumber *> *)values
           ofEffect:(NSString *)effectID error:(NSError **)error
{
  NSDictionary<NSString *, NSArray<NSNumber *> *> *ranges =
    [self rangesOfEffect: effectID];
  NSArray<NSString *> *names = [[ranges allKeys]
    sortedArrayUsingSelector: @selector(compare:)];
  for (NSString *name in values)
    {
      NSArray<NSNumber *> *range = ranges[name];
      if (range == nil)
        VERefuse(@"%@ has no value \"%@\". It has %@.", effectID, name,
                 [names count] == 0 ? @"none"
                   : [names componentsJoinedByString: @", "]);
      double value = [values[name] doubleValue];
      if (value < [range[0] doubleValue] - 1e-9
          || value > [range[1] doubleValue] + 1e-9)
        VERefuse(@"%@ of %@ has to be from %@ to %@, not %@.", name, effectID,
                 VEAgentNumberText([range[0] doubleValue], 4),
                 VEAgentNumberText([range[1] doubleValue], 4),
                 VEAgentNumberText(value, 4));
    }
  return YES;
}

static id EffectOf(VEClip *clip, NSString *effectID, NSUInteger occurrence,
                   BOOL sound)
{
  return sound
    ? (id)[clip audioEffectWithID: effectID occurrence: occurrence]
    : (id)[clip effectWithID: effectID occurrence: occurrence];
}

+ (NSString *)textOfValues:(NSDictionary<NSString *, NSNumber *> *)values
{
  NSMutableArray<NSString *> *parts = [NSMutableArray array];
  for (NSString *name in [[values allKeys]
                           sortedArrayUsingSelector: @selector(compare:)])
    [parts addObject: [NSString stringWithFormat: @"%@ %@", name,
                                VEAgentNumberText([values[name] doubleValue], 4)]];
  return [parts componentsJoinedByString: @", "];
}

#pragma mark - Effects

+ (VECommand *)addEffectForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSString *effectID = [step string: @"effect"];
  if (![self checkEffect: effectID error: error])
    return nil;
  NSArray<VEClip *> *clips = [self clipsOfStep: step forEffect: effectID
                                         error: error];
  NSDictionary *said = [step has: @"values"] ? [step numbers: @"values"] : @{};
  if (clips == nil
      || ![self checkValues: said ofEffect: effectID error: error])
    return nil;

  BOOL sound = [self isSound: effectID];
  BOOL clicks = [effectID isEqualToString: @"clicks"];
  VEProject *project = step.project;
  for (VEClip *clip in clips)
    {
      if (EffectOf(clip, effectID, 1, sound) != nil)
        VERefuse(@"%@ has this effect already. Use changeEffect.",
                 [step placeOfClip: clip]);
      if (clicks && [project eventsFileOfClip: clip] == nil)
        VERefuse(@"%@ has no clicks to highlight. They are known only for "
                 @"screen recordings that were made with VideoEdit.",
                 [step placeOfClip: clip]);
    }

  NSMutableDictionary<NSString *, NSNumber *> *values =
    [NSMutableDictionary dictionary];
  if (sound)
    {
      NSDictionary *ranges = [self rangesOfEffect: effectID];
      for (NSString *name in ranges)
        values[name] = ranges[name][2];
    }
  else if ([said count] == 0)
    [values addEntriesFromDictionary:
      [VEClip startingValuesOfEffect: effectID inFrame: step.frameSize]
        ?: @{}];
  [values addEntriesFromDictionary: said];

  NSString *how = [NSString stringWithFormat: @"the effect %@%@%@.", effectID,
    [values count] > 0 ? @" with " : @"", [self textOfValues: values]];
  [step sayOfClips: clips one: [@"gets " stringByAppendingString: how]
              many: [@"get " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Add Effect")
                  mutation: ^(VEClip *clip) {
    if (sound)
      [clip addAudioEffectWithID: effectID values: values];
    else
      [clip addEffectWithID: effectID values: values
        file: clicks ? [project eventsFileOfClip: clip] : nil];
  }];
}

/* The clips of a step when each of them has the effect that it is about. */
+ (NSArray<VEClip *> *)clipsWithEffectOfStep:(VEAgentStep *)step
                                       error:(NSError **)error
{
  NSString *effectID = [step string: @"effect"];
  NSUInteger occurrence = (NSUInteger)[step integer: @"occurrence"];
  BOOL sound = [self isSound: effectID];
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  for (VEClip *clip in clips)
    if (EffectOf(clip, effectID, occurrence, sound) == nil)
      {
        NSMutableArray *there = [NSMutableArray arrayWithArray:
          [clip.effects valueForKey: @"effectID"]];
        for (VEAudioEffect *effect in clip.audioEffects)
          [there addObject: [VEAudioEffect effectIDForType:
                               effect.effectType]];
        VERefuse(@"%@ has no effect \"%@\" number %lu. It has %@.",
                 [step placeOfClip: clip], effectID,
                 (unsigned long)occurrence, [there count] == 0 ? @"none"
                   : [there componentsJoinedByString: @", "]);
      }
  return clips;
}

+ (VECommand *)changeEffectForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [self clipsWithEffectOfStep: step error: error];
  if (clips == nil)
    return nil;
  NSString *effectID = [step string: @"effect"];
  NSUInteger occurrence = (NSUInteger)[step integer: @"occurrence"];
  BOOL sound = [self isSound: effectID];
  NSDictionary *values = [step has: @"values"] ? [step numbers: @"values"]
                                               : @{};
  if (![self checkValues: values ofEffect: effectID error: error])
    return nil;
  BOOL switches = [step has: @"enabled"], on = [step flag: @"enabled"];
  if ([values count] == 0 && !switches)
    VERefuse(@"Say \"values\", \"enabled\" or both.");
  NSMutableArray<NSString *> *how = [NSMutableArray array];
  if ([values count] > 0)
    [how addObject: [self textOfValues: values]];
  if (switches)
    [how addObject: on ? @"switched on" : @"switched off"];
  NSString *text = [NSString stringWithFormat: @"the effect %@ changed: %@.",
    effectID, [how componentsJoinedByString: @", "]];
  [step sayOfClips: clips one: [@"has " stringByAppendingString: text]
              many: [@"have " stringByAppendingString: text]];
  return [step changeClips: clips name: _(@"Set Effect Parameter")
                  mutation: ^(VEClip *clip) {
    VEEffect *effect = EffectOf(clip, effectID, occurrence, sound);
    for (NSString *name in values)
      [effect setNumber: [values[name] doubleValue] forParameterNamed: name];
    if (switches)
      effect.enabled = on;
  }];
}

+ (VECommand *)removeEffectForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [self clipsWithEffectOfStep: step error: error];
  if (clips == nil)
    return nil;
  NSString *effectID = [step string: @"effect"];
  NSUInteger occurrence = (NSUInteger)[step integer: @"occurrence"];
  BOOL sound = [self isSound: effectID];
  NSString *how = [NSString stringWithFormat: @"the effect %@.", effectID];
  [step sayOfClips: clips one: [@"loses " stringByAppendingString: how]
              many: [@"lose " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Remove Effect")
                  mutation: ^(VEClip *clip) {
    NSMutableArray *list = sound ? (id)clip.audioEffects : (id)clip.effects;
    [list removeObjectIdenticalTo:
      EffectOf(clip, effectID, occurrence, sound)];
  }];
}

+ (VECommand *)lookForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSString *look = [step string: @"look"];
  BOOL none = [look isEqualToString: @"none"];
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil || ![step checkPicture: clips error: error]
      || (!none && ![self checkEffect: look error: error]))
    return nil;
  double amount = [step number: @"amount"];
  NSString *how = none ? @"no look." : [NSString stringWithFormat:
    @"the look %@ at %@.", look, VEPercent(amount)];
  [step sayOfClips: clips one: [@"has " stringByAppendingString: how]
              many: [@"have " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Apply Look")
                  mutation: ^(VEClip *clip) {
    if (none)
      [clip removeLook];
    else
      [clip addEffectWithID: look values: @{ @"amount": @(amount) }
                       file: nil];
  }];
}

#pragma mark - Keyframes

+ (BOOL)checkProperty:(NSString *)property ofClips:(NSArray<VEClip *> *)clips
                 step:(VEAgentStep *)step error:(NSError **)error
{
  if ([property isEqualToString: @"volume"])
    return [step checkSound: clips error: error];
  return [step checkPicture: clips error: error]
    && ([property isEqualToString: @"opacity"]
        || [self checkPlaceable: clips step: step error: error]);
}

+ (VECommand *)keyframesForStep:(VEAgentStep *)step error:(NSError **)error
{
  VEClip *clip = [step clip: @"clip" error: error];
  NSString *property = [step string: @"property"];
  if (clip == nil || ![self checkProperty: property ofClips: @[ clip ]
                                     step: step error: error])
    return nil;
  NSMutableArray<NSArray<NSNumber *> *> *keys = [NSMutableArray array];
  double last = -1.0;
  for (NSDictionary *keyframe in [step list: @"keyframes"])
    {
      double at = [keyframe[@"at"] doubleValue];
      double value = [keyframe[@"value"] doubleValue];
      if (at < clip.timelineStart - 1e-6 || at > clip.timelineEnd + 1e-6)
        VERefuse(@"%@ lasts from %@ to %@, and a keyframe at %@ is outside.",
                 [step placeOfClip: clip], VESeconds(clip.timelineStart),
                 VESeconds(clip.timelineEnd), VESeconds(at));
      if (at <= last)
        VERefuse(@"The keyframes have to be in the order of the film, each at "
                 @"a time of its own; the one at %@ is not.", VESeconds(at));
      last = at;
      if (![self checkValue: value ofKeyedProperty: property ofClip: clip
                       step: step error: error])
        return nil;
      [keys addObject: @[ @(MAX(0.0, at - clip.timelineStart)), @(value) ]];
    }
  if ([keys count] == 0)
    VERefuse(@"\"keyframes\" is empty. Use removeKeyframes to take them "
             @"away.");
  VEKeyframeStyle style = VEKeyframeStyleLinear;
  VEAgentKeyframeStyleFromName([step string: @"style"], &style);
  [step sayOfClips: @[ clip ] one: [NSString stringWithFormat:
    @"has %@ of %@ between %@ and %@.", VECount([keys count], @"keyframe"),
    property, VESeconds([keys[0][0] doubleValue] + clip.timelineStart),
    VESeconds(last)] many: @""];
  return [step changeClips: @[ clip ] name: _(@"Keyframes")
                  mutation: ^(VEClip *changed) {
    [changed setKeyframes: keys style: style ofKeyedProperty: property];
  }];
}

+ (VECommand *)noKeyframesForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  NSString *property = [step string: @"property"];
  if (clips == nil)
    return nil;
  for (VEClip *clip in clips)
    if (VEAgentKeyframesOfClip(clip, property).isEmpty)
      VERefuse(@"%@ has no keyframes of %@.", [step placeOfClip: clip],
               property);
  NSString *how = [NSString stringWithFormat: @"no keyframes of %@ any more.",
                            property];
  [step sayOfClips: clips one: [@"has " stringByAppendingString: how]
              many: [@"have " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Keyframes")
                  mutation: ^(VEClip *clip) {
    [clip removeKeyframesOfKeyedProperty: property];
  }];
}

#pragma mark - The table

+ (NSArray<VEAgentOperation *> *)effectOperations
{
  VEAgentParameter *(^several)(void) = ^{
    return [VEParameter(@"clips", VEAgentClips, @"The clips.") needed];
  };
  VEAgentParameter *(^effect)(void) = ^{
    return [VEParameter(@"effect", VEAgentText, @"The id of an effect or "
      @"audio effect, as listChoices gives it.") needed];
  };
  VEAgentParameter *(^occurrence)(void) = ^{
    return [[VEParameter(@"occurrence", VEAgentInteger, @"Which one, when a "
      @"clip has several with this id, as getClip counts them.")
        from: 1 to: 1000 unit: nil] otherwise: @1];
  };
  VEAgentParameter *(^values)(void) = ^{
    return VEParameter(@"values", VEAgentNumbers, @"Numbers of the effect by "
      @"their names, such as {\"radius\": 8}. What each may be is in "
      @"listChoices.");
  };
  VEAgentParameter *(^property)(void) = ^{
    return [[VEParameter(@"property", VEAgentChoice, @"What changes.")
              choices: VEAgentKeyframeProperties()] needed];
  };
  return @[
    VEOperation(@"addEffect", @"Puts an effect on the picture or the sound of "
      @"clips. Without values it starts so that it can be noticed.", @[
        several(), effect(), values() ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self addEffectForStep: step error: error];
      }),
    VEOperation(@"changeEffect", @"Changes numbers of an effect that is there, "
      @"or switches it off and on.", @[
        several(), effect(), occurrence(), values(),
        [VEParameter(@"enabled", VEAgentFlag, @"Off keeps its numbers.")
          otherwise: @YES] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self changeEffectForStep: step error: error];
      }),
    VEOperation(@"removeEffect", @"Takes an effect away.", @[
        several(), effect(), occurrence() ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self removeEffectForStep: step error: error];
      }),
    VEOperation(@"applyLook", @"Gives clips a look, a mixture of colors, in "
      @"the place of another one.", @[
        several(),
        [[VEParameter(@"look", VEAgentChoice, @"Which look.")
          choices: [@[ @"none" ] arrayByAddingObjectsFromArray: [self looks]]]
          needed],
        [[VEParameter(@"amount", VEAgentNumber, @"How much of it: 0 is the "
                      @"picture as it was, 1 all of the look.")
          from: 0.0 to: 1.0 unit: nil] otherwise: @1] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self lookForStep: step error: error];
      }),
    VEOperation(@"setKeyframes", @"Lets a value change during a clip; the "
      @"keyframes take the place of those that the property has.", @[
        [VEParameter(@"clip", VEAgentClip, @"The clip.") needed],
        property(),
        [[VEParameter(@"keyframes", VEAgentRecords, @"In the order of the "
                      @"film.") fields: @[
            [VEParameter(@"at", VEAgentMoment, @"A time of the film within the "
                         @"clip.") needed],
            [VEParameter(@"value", VEAgentNumber, @"Scale 1 fits the frame, "
                         @"positions are pixels of the film from the middle, "
                         @"rotation is in degrees, opacity goes from 0 to 1 "
                         @"and volume from 0 to 2.") needed] ]] needed],
        [[VEParameter(@"style", VEAgentChoice, @"How the value gets from one "
                      @"keyframe to the next: evenly, starting and stopping "
                      @"gently, or with a jump.")
          choices: VEAgentKeyframeStyleNames()] otherwise: @"linear"] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self keyframesForStep: step error: error];
      }),
    VEOperation(@"removeKeyframes", @"Takes all keyframes of a property away. "
      @"Opacity and volume are then what is set for the whole clip; scale, "
      @"position and rotation are as recorded.", @[ several(), property() ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self noKeyframesForStep: step error: error];
      }) ];
}

@end
