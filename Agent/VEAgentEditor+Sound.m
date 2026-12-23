/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor+Operations.h"

#import "VEAgentSupport.h"
#import "VEClip+Edits.h"
#import "VEProject+Clips.h"

@implementation VEAgentEditor (Sound)

+ (VECommand *)volumeForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil || ![step checkSound: clips error: error])
    return nil;
  double volume = [step number: @"volume"] / 100.0;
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
        [[VEParameter(@"volume", VEAgentNumber, @"100 is as recorded.")
          from: 0.0 to: 200.0 unit: @"percent"] needed] ],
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
      }) ];
}

@end
