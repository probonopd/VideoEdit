/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What is done to one clip, whoever asks for it. */

#import <Foundation/Foundation.h>
#include <math.h>
#import "Testing.h"
#import "VEAudioEffect.h"
#import "VEClip+Edits.h"
#import "VEClip+Effects.h"
#import "VEDuckingEffect.h"
#import "VESpeedKeyframe.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  VEClip *clip = [[VEClip clipWithAssetID: @"film"] autorelease];
  clip.sourceIn = 2.0;
  clip.sourceOut = 10.0;
  clip.timelineStart = 5.0;
  [clip.speedKeyframes addObject:
    [VESpeedKeyframe keyframeWithTime: 0.0 speed: 3.0]];
  [clip playAtSpeed: 2.0 keepsPitch: nil];
  PASS(clip.speed == 2.0 && clip.keepsPitch
       && [clip.speedKeyframes count] == 0, "one speed for the whole clip");
  [clip playAtSpeed: 2.0 keepsPitch: @NO];
  PASS(!clip.keepsPitch, "with the pitch of a tape");
  PASS_EXCEPTION([clip playAtSpeed: 21.0 keepsPitch: nil],
                 NSInvalidArgumentException, "no speed out of range");

  PASS([clip boundaryForSourceTime: 4.0] == 6.0
       && [clip boundaryForSourceTime: 0.0] == 4.0,
       "where a moment of the media is in the film");
  clip.reversed = YES;
  PASS([clip boundaryForSourceTime: 4.0] == 8.0, "and played backwards");

  clip.muted = YES;
  [clip.volumeKeyframes setValue: 0.2 atTime: 1.0];
  [clip playAtVolume: 1.5];
  PASS(clip.volume == 1.5 && !clip.muted && clip.volumeKeyframes.isEmpty,
       "one volume for the whole clip");

  [clip rotateBy: 270.0];
  [clip rotateBy: 180.0];
  PASS(clip.rotationDegrees == 90.0, "turned once around");
  [clip rotateBy: -180.0];
  PASS(clip.rotationDegrees == 270.0, "and back");

  NSSize frame = NSMakeSize(1920, 1080);
  [clip addEffectWithID: @"warm" values: nil file: nil];
  [clip addEffectWithID: @"blur" values:
    [VEClip startingValuesOfEffect: @"blur" inFrame: frame] file: nil];
  [clip addEffectWithID: @"sepia" values: @{ @"amount": @0.5 } file: nil];
  PASS([clip.effects count] == 2
       && [clip.effects[0].effectID isEqual: @"sepia"]
       && [clip.effects[0] valueForParameterNamed: @"amount"] == 0.5
       && [clip.effects[1] valueForParameterNamed: @"radius"] == 8.0,
       "one look takes the place of another");
  PASS_EXCEPTION([clip addEffectWithID: @"glow" values: nil file: nil],
                 NSInvalidArgumentException, "no unknown effect");
  [clip addEffectWithID: @"blur" values: nil file: nil];
  PASS([clip effectWithID: @"blur" occurrence: 2] == clip.effects[2]
       && [clip effectWithID: @"blur" occurrence: 3] == nil,
       "the second of a kind");
  [clip removeLook];
  PASS([clip.effects count] == 2, "no look, and the rest stays");
  [clip addAudioEffectWithID: @"reverb" values: @{ @"wetDry": @0.3 }];
  PASS([[clip audioEffectWithID: @"reverb" occurrence: 1]
         valueForParameterNamed: @"wetDry"] == 0.3
       && [clip audioEffectWithID: @"eq" occurrence: 1] == nil,
       "an effect of the sound");

  BOOL ranged = YES;
  for (VEAudioEffectType type = VEAudioEffectTypeEQ;
       type <= VEAudioEffectTypeNormalize; type++)
    for (NSString *name in [VEAudioEffect parameterNamesForType: type])
      {
        NSArray<NSNumber *> *range =
          [VEAudioEffect rangeOfParameter: name ofType: type];
        ranged = ranged && [range[0] doubleValue] <= [range[2] doubleValue]
          && [range[2] doubleValue] <= [range[1] doubleValue];
      }
  PASS(ranged, "every number of them has a range");

  [clip.effects removeAllObjects];
  [clip cropLeft: 10 top: 0 right: 0 bottom: 5];
  [clip cropLeft: 20 top: 0 right: 0 bottom: 0];
  PASS([clip.effects count] == 1
       && [clip.effects[0] valueForParameterNamed: @"left"] == 20.0
       && [clip.effects[0] valueForParameterNamed: @"bottom"] == 0.0,
       "a crop is changed, not added to");
  [clip cropLeft: 0 top: 0 right: 0 bottom: 0];
  PASS([clip.effects count] == 0, "and gone when nothing is cut off");

  [clip setKeyframes: @[ @[ @0, @1 ], @[ @2, @3 ] ]
               style: VEKeyframeStyleSmooth ofKeyedProperty: @"scale"];
  PASS(clip.scaleKeyframes.count == 2
       && [clip.scaleKeyframes valueAtTime: 1.0] == 2.0
       && [clip.scaleKeyframes styleAtTime: 0.0] == VEKeyframeStyleSmooth,
       "keyframes");
  [clip setValue: 0.5 ofKeyedProperty: @"scale"];
  PASS(clip.scaleKeyframes.count == 1
       && [clip.scaleKeyframes valueAtTime: 5.0] == 0.5,
       "one size for the whole clip");
  [clip setValue: 1.0 ofKeyedProperty: @"scale"];
  PASS(clip.scaleKeyframes.isEmpty, "as recorded needs no key");
  [clip setKeyframes: @[ @[ @1, @0 ] ] style: VEKeyframeStyleLinear
     ofKeyedProperty: @"opacity"];
  [clip setValue: 0.7 ofKeyedProperty: @"opacity"];
  PASS(clip.opacity == 0.7 && clip.opacityKeyframes.isEmpty,
       "one opacity for the whole clip");

  [clip stopDucking];
  PASS(clip.duckingEffect == nil, "nothing to stop");
  [clip duckOthersBy: 0.8 transition: 0.5];
  PASS(clip.duckingEffect.isEnabled && clip.duckingEffect.reduction == 0.8,
       "others are lowered");
  [clip stopDucking];
  PASS(!clip.duckingEffect.isEnabled && clip.duckingEffect.reduction == 0.8,
       "and not any more, with the numbers kept");
  [arp release];
  return 0;
}
