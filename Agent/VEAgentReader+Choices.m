/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentReaderPrivate.h"
#import "VEAgentEditor.h"

#import "InspectorController.h"
#import "VEAudioEffect.h"
#import "VEClip+Effects.h"
#import "VEEffectCatalog.h"
#import "VEMediaFeatures.h"
#import "VETitleTemplate.h"
#import "VETransitionModel.h"

/* The inspector says in which unit a number is shown and, for the effects of
 * the sound, how far it goes. There is no second table of that here. */
typedef struct
{
  NSString *format;
  double factor;
} VEShownUnit;

@interface InspectorController (Units)
- (VEShownUnit)unitOfParameter:(VEEffectParameterSpec *)spec
                      ofEffect:(VEEffectDefinition *)effect;
- (NSArray *)scaleOfParameter:(NSString *)name
                ofAudioEffect:(VEAudioEffectType)type;
@end

static InspectorController *Units (void)
{
  static InspectorController *inspector = nil;
  if (inspector == nil)
    inspector = [InspectorController new];
  return inspector;
}

/* "min", "max" and "default" are what is stored and what an operation takes;
 * the unit says how the inspector shows it: "%, times 100" is 40 % for 0.4. */
static NSDictionary *Number (double least, double most, double standard,
                             NSString *format, double factor)
{
  NSMutableDictionary *number = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"min": VEAgentValue (least), @"max": VEAgentValue (most),
       @"default": VEAgentValue (standard) }];
  NSRange end = [format rangeOfString: @"f"];
  NSString *unit = [[[format substringFromIndex: NSMaxRange (end)]
    stringByReplacingOccurrencesOfString: @"%%" withString: @"%"]
    stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  if (factor != 1.0)
    unit = [NSString stringWithFormat: @"%@, times %g", unit, factor];
  if ([unit length] > 0)
    number[@"unit"] = unit;
  return number;
}

@implementation VEAgentReader (Choices)

+ (NSArray<NSDictionary *> *)choiceMethods
{
  return @[
    @{ @"name": @"listChoices", @"tool": @"list_choices",
       @"description":
         @"What can be put on a clip, with the ids that apply_changes takes: "
         @"effects and audio effects with their numbers, looks, transitions, "
         @"title styles and motion. Without \"kind\" everything in short; "
         @"with it one kind and what each does. With \"operations\" "
         @"instead all parameters of these operations of apply_changes.",
       @"inputSchema": VEAgentParameters (@{
         @"kind": VEAgentWordSchema ([self kinds],
                                     @"The only kind to list."),
         @"operations": @{ @"type": @"array", @"minItems": @1,
           @"items": @{ @"type": @"string" }, @"description":
             @"Names of operations, such as setKeyframes. Only they are "
             @"described." } }, nil) } ];
}

+ (NSArray<NSString *> *)kinds
{
  return @[ @"effects", @"audioEffects", @"looks", @"transitions",
            @"titleStyles", @"motion", @"blendModes", @"keyframes" ];
}

+ (NSDictionary<NSString *, NSDictionary *> *)
    numbersOfEffect:(NSString *)effectID
{
  VEEffectDefinition *definition =
    [VEEffectCatalog definitionForEffectID: effectID];
  NSMutableDictionary *numbers = [NSMutableDictionary dictionary];
  for (VEEffectParameterSpec *spec in definition.parameters)
    {
      VEShownUnit unit = [Units () unitOfParameter: spec ofEffect: definition];
      numbers[spec.name] = Number (spec.minimumValue, spec.maximumValue,
                                   spec.defaultValue, unit.format,
                                   unit.factor);
    }
  return numbers;
}

+ (NSDictionary<NSString *, NSDictionary *> *)
    numbersOfAudioEffect:(VEAudioEffectType)type
{
  NSMutableDictionary *numbers = [NSMutableDictionary dictionary];
  for (NSString *name in [VEAudioEffect parameterNamesForType: type])
    {
      NSArray *scale = [Units () scaleOfParameter: name ofAudioEffect: type];
      double factor = [scale[1] doubleValue];
      numbers[name] = Number ([scale[2] doubleValue] / factor,
                              [scale[3] doubleValue] / factor,
                              [scale[4] doubleValue] / factor, scale[0],
                              factor);
    }
  return numbers;
}

/* What an effect does, only when one asks for the kind: it is most of the
 * text. */
static void Explain (NSMutableDictionary *entry, NSString *text, BOOL explain)
{
  if (explain && [text length] > 0)
    entry[@"help"] = text;
}

static void Mark (NSMutableDictionary *entry, BOOL usable)
{
  if (!usable)
    entry[@"notOnThisSystem"] = @YES;
}

+ (NSArray *)effectsExplained:(BOOL)explain
{
  NSMutableArray *all = [NSMutableArray array];
  for (VEEffectDefinition *definition in [VEEffectCatalog allEffects])
    {
      NSDictionary *numbers = [self numbersOfEffect: definition.effectID];
      NSMutableArray *parameters = [NSMutableArray array];
      for (VEEffectParameterSpec *spec in definition.parameters)
        {
          NSMutableDictionary *entry = [NSMutableDictionary
            dictionaryWithDictionary: numbers[spec.name]];
          entry[@"name"] = spec.name;
          Explain (entry, spec.helpText, explain);
          [parameters addObject: entry];
        }
      NSMutableDictionary *entry = [NSMutableDictionary
        dictionaryWithDictionary: @{ @"id": definition.effectID,
          @"label": definition.label,
          @"category": VEEffectCategoryDisplayName (definition.category),
          @"parameters": parameters }];
      if (definition.needsFile)
        entry[@"needsFile"] = @YES;
      Explain (entry, definition.helpText, explain);
      Mark (entry, [VEMediaFeatures canUseEffect: definition.effectID]);
      [all addObject: entry];
    }
  return all;
}

+ (NSArray *)audioEffectsExplained:(BOOL)explain
{
  NSMutableArray *all = [NSMutableArray array];
  for (VEAudioEffectType type = VEAudioEffectTypeEQ;
       type <= VEAudioEffectTypeNormalize; type++)
    {
      NSDictionary *numbers = [self numbersOfAudioEffect: type];
      NSMutableArray *parameters = [NSMutableArray array];
      for (NSString *name in [VEAudioEffect parameterNamesForType: type])
        {
          NSMutableDictionary *entry =
            [NSMutableDictionary dictionaryWithDictionary: numbers[name]];
          entry[@"name"] = name;
          entry[@"label"] = [VEAudioEffect labelForParameter: name
                                                      ofType: type];
          Explain (entry, [VEAudioEffect helpTextForParameter: name
                                                       ofType: type], explain);
          [parameters addObject: entry];
        }
      NSMutableDictionary *entry = [NSMutableDictionary
        dictionaryWithDictionary: @{
          @"id": [VEAudioEffect effectIDForType: type],
          @"label": [VEAudioEffect humanLabelForType: type],
          @"parameters": parameters }];
      Explain (entry, [VEAudioEffect helpTextForType: type], explain);
      Mark (entry, [VEMediaFeatures canUseAudioEffect: type]);
      [all addObject: entry];
    }
  return all;
}

/* What applyLook takes. */
+ (NSArray *)looksExplained:(BOOL)explain
{
  NSMutableArray *all = [NSMutableArray array];
  for (VEEffectDefinition *look in [VEEffectCatalog allEffects])
    if ([VEClip isLook: look.effectID])
      {
        NSMutableDictionary *entry = [NSMutableDictionary
          dictionaryWithDictionary: @{ @"id": look.effectID,
                                       @"label": look.label }];
        Explain (entry, look.helpText, explain);
        Mark (entry, [VEMediaFeatures canUseEffect: look.effectID]);
        [all addObject: entry];
      }
  return all;
}

+ (NSArray *)transitionsExplained:(BOOL)explain
{
  NSMutableArray *all = [NSMutableArray array];
  for (NSString *identity in [VETransitionModel offeredTransitionIDs])
    {
      NSMutableDictionary *entry = [NSMutableDictionary
        dictionaryWithDictionary: @{ @"id": identity,
          @"label": [VETransitionModel displayNameForTransitionID:
                                         identity] }];
      VETransitionModel *transition =
        [[VETransitionModel transitionWithID: identity
                             durationSeconds: 1.0] autorelease];
      if (explain && [transition overlapsClips])
        entry[@"help"] = @"Overlaps the two clips by its duration, so that "
                         @"the storyline gets shorter by it.";
      Mark (entry, [VEMediaFeatures canUseTransition: identity]);
      [all addObject: entry];
    }
  return all;
}

+ (NSArray *)titleStylesExplained:(BOOL)explain
{
  NSMutableArray *all = [NSMutableArray array];
  for (VETitleTemplate *style in [VETitleTemplate allTemplates])
    {
      NSMutableDictionary *entry = [NSMutableDictionary
        dictionaryWithDictionary: @{ @"id": style.templateID,
                                     @"label": style.name ?: @"" }];
      if (explain)
        [entry addEntriesFromDictionary: @{
          @"x": VEAgentValue (style.positionX),
          @"y": VEAgentValue (style.positionY),
          @"fontSizeOf1080": VEAgentValue (style.fontSize) }];
      Explain (entry, style.templateDescription, explain);
      [all addObject: entry];
    }
  return all;
}

+ (NSArray *)motionExplained:(BOOL)explain
{
  NSMutableArray *all = [NSMutableArray array];
  NSArray *names = VEAgentMotionNames ();
  for (NSUInteger i = 0; i < [names count]; i++)
    {
      NSMutableDictionary *entry = [NSMutableDictionary
        dictionaryWithDictionary: @{ @"id": names[i],
          @"label": VEAutoMotionPresetGetTitle ((VEAutoMotionPreset)i) }];
      Explain (entry, @"A slow movement over the whole length of a picture "
                      @"clip.", explain && i > 0);
      [all addObject: entry];
    }
  return all;
}

+ (NSArray *)choicesOfKind:(NSString *)kind explained:(BOOL)explain
{
  if ([kind isEqualToString: @"effects"])
    return [self effectsExplained: explain];
  if ([kind isEqualToString: @"audioEffects"])
    return [self audioEffectsExplained: explain];
  if ([kind isEqualToString: @"looks"])
    return [self looksExplained: explain];
  if ([kind isEqualToString: @"transitions"])
    return [self transitionsExplained: explain];
  if ([kind isEqualToString: @"titleStyles"])
    return [self titleStylesExplained: explain];
  if ([kind isEqualToString: @"motion"])
    return [self motionExplained: explain];
  NSMutableArray *all = [NSMutableArray array];
  for (NSString *name in [kind isEqualToString: @"blendModes"]
         ? VEAgentBlendNames () : VEAgentKeyframeProperties ())
    [all addObject: @{ @"id": name }];
  return all;
}

+ (id)listChoices:(NSDictionary *)params document:(VideoDocument *)document
            error:(NSError **)error
{
  (void)document;
  if (params[@"operations"] != nil)
    {
      if (params[@"kind"] != nil)
        {
          *error = VEAgentError (VEAgentErrorParameters,
            @"Ask for a \"kind\" or for \"operations\", not for both.");
          return nil;
        }
      NSArray *operations =
        [VEAgentEditor operationsNamed: params[@"operations"] error: error];
      return operations == nil ? nil : @{ @"operations": operations };
    }
  NSString *only = params[@"kind"];
  NSMutableDictionary *answer = [NSMutableDictionary dictionary];
  for (NSString *kind in only != nil ? @[ only ] : [self kinds])
    answer[kind] = [self choicesOfKind: kind explained: only != nil];
  if (only == nil || [only isEqualToString: @"keyframes"])
    answer[@"keyframeStyles"] = VEAgentKeyframeStyleNames ();
  return answer;
}

@end
