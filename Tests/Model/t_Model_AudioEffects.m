/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VEAudioEffect (SPEC 19), including the
 * loudness normalization every audio-bearing clip can have. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEAudioEffect.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  PASS_EQUAL([VEAudioEffect humanLabelForType: VEAudioEffectTypeNormalize],
             @"Loudness Normalization", "loudness normalization has a name");
  PASS_EQUAL([VEAudioEffect effectIDForType: VEAudioEffectTypeNormalize],
             @"normalize", "and an identifier of its own");
  PASS([VEAudioEffect typeForEffectID: @"normalize"]
         == VEAudioEffectTypeNormalize,
       "which reads back as the same effect");

  VEAudioEffect *effect =
    [VEAudioEffect audioEffectWithType: VEAudioEffectTypeNormalize
                                params: @{ @"target": @(-18.0) }];
  PASS([effect valueForParameterNamed: @"target"] == -18.0,
       "the target loudness is kept");

  VEAudioEffect *loaded = [VEAudioEffect audioEffectWithSerializedRepresentation:
                            [effect serializedRepresentation]];
  PASS(loaded.effectType == VEAudioEffectTypeNormalize
       && [loaded valueForParameterNamed: @"target"] == -18.0,
       "and survives saving the project");

  /* Parameters stay editable after the effect was built from a
   * dictionary, which is what the inspector's sliders do. */
  PASS_RUNS([effect setNumber: -16.0 forParameterNamed: @"target"],
            "a parameter can be changed after the effect was created");
  PASS([effect valueForParameterNamed: @"target"] == -16.0,
       "and keeps the new value");
  PASS_RUNS([loaded setNumber: -20.0 forParameterNamed: @"target"],
            "the same goes for an effect read from a project");

  /* Effects are made and let go whenever the inspector rebuilds. */
  PASS_RUNS(({
    for (int i = 0; i < 200; i++)
      {
        VEAudioEffect *e =
          [VEAudioEffect audioEffectWithType: VEAudioEffectTypeReverb
                                      params: @{ @"roomSize": @(0.5) }];
        [[e copy] release];
        [e release];
      }
  }), "audio effects can be created and released without corrupting the heap");

  /* Every type has a label and an identifier, so nothing shows up blank
   * in the menu or in a saved project. */
  for (VEAudioEffectType type = VEAudioEffectTypeEQ;
       type <= VEAudioEffectTypeNormalize; type++)
    {
      NSString *label = [VEAudioEffect humanLabelForType: type];
      NSString *identifier = [VEAudioEffect effectIDForType: type];
      PASS([label length] > 0 && [identifier length] > 0
           && [VEAudioEffect typeForEffectID: identifier] == type,
           "audio effect %ld is named and identified", (long)type);
      BOOL explained = [[VEAudioEffect helpTextForType: type] length] > 0
        && [[VEAudioEffect parameterNamesForType: type] count] > 0;
      for (NSString *name in [VEAudioEffect parameterNamesForType: type])
        if ([[VEAudioEffect labelForParameter: name ofType: type] length] == 0
            || [[VEAudioEffect helpTextForParameter: name
                                             ofType: type] length] == 0)
          explained = NO;
      PASS(explained, "and it and its numbers are explained");
    }

  PASS_EQUAL([VEAudioEffect humanLabelForType: VEAudioEffectTypeNoiseReduction],
             @"Noise Gate", "a gate is called a gate");
  NSArray *numbers = @[ @"threshold", @"ratio", @"attack", @"release" ];
  PASS_EQUAL([VEAudioEffect parameterNamesForType: VEAudioEffectTypeCompressor],
             numbers, "a compressor has its four numbers");
  PASS_EXCEPTION([VEAudioEffect labelForParameter: @"no"
                                           ofType: VEAudioEffectTypeEQ],
                 NSInvalidArgumentException, "an unknown number is refused");

  VEAudioEffect *gate = [[VEAudioEffect audioEffectWithSerializedRepresentation:
    @{ @"effect-id": [VEAudioEffect effectIDForType: VEAudioEffectTypeReverb],
       @"params": @{} }] autorelease];
  PASS(gate.enabled, "an effect from an older project is switched on");
  gate.enabled = NO;
  VEAudioEffect *back = [[VEAudioEffect audioEffectWithSerializedRepresentation:
    [gate serializedRepresentation]] autorelease];
  PASS(!back.enabled && ![[[gate copy] autorelease] enabled],
       "one that is switched off stays off when saved and copied");

  [effect release];
  [loaded release];
  [arp release];
  return 0;
}
