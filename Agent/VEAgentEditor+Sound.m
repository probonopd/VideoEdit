/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor+Operations.h"

#import "VEAgentSupport.h"
#import "VEClip+Edits.h"
#import "VEClip+Effects.h"
#import "VEProject+Clips.h"
#import "VEVoiceCache.h"
#import "VoiceEnhanceSettings.h"

#include <math.h>

@implementation VEAgentEditor (Sound)

+ (VECommand *)volumeForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil || ![step checkSound: clips error: error])
    return nil;
  double volume = [step number: @"volume"];
  NSString *how = [NSString stringWithFormat: @"at %@ volume all the time.",
                            VEPercent(volume)];
  [step sayOfClips: clips one: [@"is heard " stringByAppendingString: how]
              many: [@"are heard " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Set Volume")
                  mutation: ^(VEClip *clip) {
    [clip playAtVolume: volume];
  }];
}

+ (VECommand *)muteForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil || ![step checkSound: clips error: error])
    return nil;
  BOOL muted = [step flag: @"muted"];
  [step sayOfClips: clips one: muted ? @"is silent." : @"is heard."
              many: muted ? @"are silent." : @"are heard."];
  return [step changeClips: clips name: _(@"Mute") mutation: ^(VEClip *clip) {
    clip.muted = muted;
  }];
}

+ (VECommand *)fadesForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil)
    return nil;
  NSDictionary *fades = @{ @"soundIn": @"fadeInSeconds",
                           @"soundOut": @"fadeOutSeconds",
                           @"pictureIn": @"opacityFadeInDuration",
                           @"pictureOut": @"opacityFadeOutDuration" };
  NSDictionary *words = @{ @"soundIn": @"sound in",
                           @"soundOut": @"sound out",
                           @"pictureIn": @"picture in",
                           @"pictureOut": @"picture out" };
  NSMutableDictionary<NSString *, NSNumber *> *values =
    [NSMutableDictionary dictionary];
  NSMutableArray<NSString *> *how = [NSMutableArray array];
  for (NSString *fade in @[ @"soundIn", @"soundOut", @"pictureIn",
                            @"pictureOut" ])
    if ([step has: fade])
      {
        double seconds = [step number: fade];
        values[fades[fade]] = @(seconds);
        [how addObject: [NSString stringWithFormat: @"%@ %@", words[fade],
                                  VESeconds(seconds)]];
        for (VEClip *clip in clips)
          if (seconds > clip.timelineDuration / 2.0 + 1e-6)
            VERefuse(@"%@ lasts %@, so a fade of it can take %@ and not %@.",
                     [step placeOfClip: clip],
                     VESeconds(clip.timelineDuration),
                     VESeconds(clip.timelineDuration / 2.0),
                     VESeconds(seconds));
      }
  if ([how count] == 0)
    VERefuse(@"Say at least one of soundIn, soundOut, pictureIn and "
             @"pictureOut.");
  BOOL sound = [step has: @"soundIn"] || [step has: @"soundOut"];
  BOOL picture = [step has: @"pictureIn"] || [step has: @"pictureOut"];
  if ((sound && ![step checkSound: clips error: error])
      || (picture && ![step checkPicture: clips error: error]))
    return nil;
  NSString *text = [how componentsJoinedByString: @", "];
  [step sayOfClips: clips
    one: [NSString stringWithFormat: @"fades: %@.", text]
    many: [NSString stringWithFormat: @"fade: %@.", text]];
  return [step changeClips: clips name: _(@"Set Fades")
                  mutation: ^(VEClip *clip) {
    for (NSString *key in values)
      [clip setValue: values[key] forKey: key];
  }];
}

+ (VECommand *)gainForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil || ![step checkSound: clips error: error])
    return nil;
  double gain = [step number: @"gain"];
  NSString *how = [NSString stringWithFormat: @"a gain of %@ dB.",
                            VEAgentNumberText(20.0 * log10(gain), 1)];
  [step sayOfClips: clips one: [@"has " stringByAppendingString: how]
              many: [@"have " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Audio Gain")
                  mutation: ^(VEClip *clip) { clip.audioGain = gain; }];
}

+ (VECommand *)duckingForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil || ![step checkSound: clips error: error])
    return nil;
  BOOL on = [step flag: @"on"];
  double reduction = [step number: @"reduction"];
  double seconds = [step number: @"transitionDuration"];
  NSString *how = !on ? @"no longer."
    : [NSString stringWithFormat: @"by %@ while heard, within %@.",
        VEPercent(reduction), VESeconds(seconds)];
  [step sayOfClips: clips
    one: [@"lowers all other sound " stringByAppendingString: how]
    many: [@"lower all other sound " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Audio Ducking")
                  mutation: ^(VEClip *clip) {
    if (on)
      [clip duckOthersBy: reduction transition: seconds];
    else
      [clip stopDucking];
  }];
}

+ (VECommand *)voiceForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil || ![step checkSound: clips error: error])
    return nil;
  BOOL on = [step flag: @"on"];
  NSString *strength = [step has: @"strength"] ? [step string: @"strength"]
                                               : nil;
  if (!on && strength != nil)
    VERefuse(@"\"strength\" belongs to \"on\": true.");
  NSUInteger preset = strength == nil ? 0
    : [[self voiceStrengths] indexOfObject: strength];
  NSString *how = !on ? @"the voice as recorded."
    : [NSString stringWithFormat: @"the voice enhanced%@.", strength == nil
        ? @"" : [@", strength " stringByAppendingString: strength]];
  [step sayOfClips: clips one: [@"has " stringByAppendingString: how]
              many: [@"have " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Enhance Voice")
                  mutation: ^(VEClip *clip) {
    [VEVoiceRequest setEnhancesVoice: on ofClip: clip];
    if (strength != nil)
      clip.voiceSettings = [[[VEVoiceRequest settingsOfClip: clip]
        settingsWithOtherPreset: (VoiceEnhancePreset)preset]
          dictionaryRepresentation];
  }];
}

/* In the order of VoiceEnhancePreset. */
+ (NSArray<NSString *> *)voiceStrengths
{
  return @[ @"light", @"medium", @"strong" ];
}

+ (NSArray<VEAgentOperation *> *)soundOperations
{
  VEAgentParameter *(^several)(void) = ^{
    return [VEParameter(@"clips", VEAgentClips, @"The clips.") needed];
  };
  VEAgentParameter *(^fade)(NSString *, NSString *) =
    ^(NSString *name, NSString *what) {
      return [VEParameter(name, VEAgentNumber, what)
               from: 0.0 to: 60.0 unit: @"seconds, up to half of the clip"];
    };
  return @[
    VEOperation(@"setVolume", @"One volume for the whole clip, which is then "
      @"heard; volume keyframes go.", @[
        several(),
        [[VEParameter(@"volume", VEAgentNumber, @"1 is as recorded, 0.5 half "
                      @"of it, 0 silence.") from: 0.0 to: 2.0 unit: nil]
          needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self volumeForStep: step error: error];
      }),
    VEOperation(@"muteClips", @"Makes clips silent, or heard again with the "
      @"volume they had.", @[
        several(),
        [VEParameter(@"muted", VEAgentFlag, @"False for heard again.")
          otherwise: @YES] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self muteForStep: step error: error];
      }),
    VEOperation(@"setFades", @"Lets the sound or the picture of clips come "
      @"slowly at their beginning and go slowly at their end; 0 for no fade.",
      @[
        several(),
        fade(@"soundIn", @"How long the sound takes to come."),
        fade(@"soundOut", @"How long the sound takes to go."),
        fade(@"pictureIn", @"How long the picture takes to come."),
        fade(@"pictureOut", @"How long the picture takes to go.") ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self fadesForStep: step error: error];
      }),
    VEOperation(@"setGain", @"Raises or lowers a recording as a whole, before "
      @"its volume, fades and keyframes.", @[
        several(),
        [[VEParameter(@"gain", VEAgentNumber, @"1 is as recorded, 2 is 6 dB "
                      @"louder, 0.5 is 6 dB quieter.")
          from: 0.01 to: 3.98 unit: nil] needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self gainForStep: step error: error];
      }),
    VEOperation(@"setDucking", @"Audio Ducking: lowers the music and all "
      @"other sound while these clips play. Say it of the voice, not of the "
      @"music.", @[
        several(),
        [VEParameter(@"on", VEAgentFlag, @"False to stop it.")
          otherwise: @YES],
        [[VEParameter(@"reduction", VEAgentNumber, @"How much the other sound "
                      @"is lowered; 1 silences it.")
          from: 0.0 to: 1.0 unit: nil] otherwise: @0.5],
        [[VEParameter(@"transitionDuration", VEAgentNumber, @"How long it "
                      @"takes to go down and to come back.")
          from: 0.1 to: 2.0 unit: @"seconds"] otherwise: @0.3] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self duckingForStep: step error: error];
      }),
    VEOperation(@"enhanceVoice", @"Makes speech clear: less noise, an even "
      @"level and the usual loudness. The media file stays as it is.", @[
        several(),
        [VEParameter(@"on", VEAgentFlag, @"False for as recorded.")
          otherwise: @YES],
        [VEParameter(@"strength", VEAgentChoice, @"How much is done; medium, "
                     @"or as it was set before, when left out.")
          choices: [self voiceStrengths]] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self voiceForStep: step error: error];
      }) ];
}

@end
