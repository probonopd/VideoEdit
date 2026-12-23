/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor+Operations.h"

#import "VEAgentSupport.h"
#import "VEClip+Edits.h"
#import "VEFilmEdits.h"
#import "VEProject+Clips.h"

@implementation VEAgentEditor (Speed)

/* A clip that became longer may run into the next one. */
+ (void)checkRoomOf:(NSArray<VEClip *> *)clips afterStep:(VEAgentStep *)step
{
  step.afterwards = ^BOOL(NSError **error) {
    return [step checkRoomOfClips: clips error: error];
  };
}

+ (VECommand *)speedForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil || ![step checkMoving: clips error: error])
    return nil;
  double speed = [step number: @"speed"];
  NSNumber *pitch = [step has: @"keepPitch"]
    ? [NSNumber numberWithBool: [step flag: @"keepPitch"]] : nil;
  for (VEClip *clip in clips)
    if (clip.sourceDuration / speed < VEShortestClip)
      VERefuse(@"%@ would last less than 0.1 s. %@ is the fastest for it.",
               [step placeOfClip: clip],
               VEAgentNumberText(clip.sourceDuration / VEShortestClip, 1));
  NSString *how = [NSString stringWithFormat: @"at %@ times the speed%@.",
    VEAgentNumberText(speed, 3), pitch == nil ? @""
      : [pitch boolValue] ? @", keeping the pitch of the sound"
      : @", with the pitch of the sound changing along"];
  [step sayOfClips: clips one: [@"plays " stringByAppendingString: how]
              many: [@"play " stringByAppendingString: how]];
  NSArray<VEClip *> *along = [VEFilmEdits soundsOfClips: clips
                          thatPlayAlong: YES inProject: step.project];
  if ([along count] > 0)
    step.text = [step.text stringByAppendingFormat: @" The sound on %@ that "
      @"was recorded with %@ plays along with it.",
      [step.timeline nameForTrack:
        [step.timeline trackContainingClipID: along[0].uniqueID]],
      [clips count] == 1 ? @"it" : @"them"];
  for (VEClip *clip in clips)
    for (VEClip *sound in [VEFilmEdits soundsOfClips: @[ clip ]
                             thatPlayAlong: NO inProject: step.project])
      if (![clips containsObject: sound])
        [step.run warn: [NSString stringWithFormat: @"The sound on %@ that "
          @"was recorded with %@ lasts from %@ to %@, longer than the clip, "
          @"and keeps its speed: it does not fit the picture any more. Cut it "
          @"with splitClip at both ends of the clip first.",
          [step.timeline nameForTrack:
            [step.timeline trackContainingClipID: sound.uniqueID]],
          [step placeOfClip: clip], VESeconds(sound.timelineStart),
          VESeconds(sound.timelineEnd)]];
  [self checkRoomOf: [clips arrayByAddingObjectsFromArray: along]
          afterStep: step];
  return [VEFilmEdits commandToPlayClips: clips atSpeed: speed
                              keepsPitch: pitch inProject: step.project
                                    name: _(@"Change Speed")];
}

+ (VECommand *)reverseForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil || ![step checkMoving: clips error: error])
    return nil;
  BOOL reversed = [step flag: @"reversed"];
  NSString *how = reversed ? @"backwards." : @"forwards.";
  [step sayOfClips: clips one: [@"plays " stringByAppendingString: how]
              many: [@"play " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Play Backwards")
                  mutation: ^(VEClip *clip) {
    clip.reversed = reversed;
  }];
}

+ (VECommand *)freezeForStep:(VEAgentStep *)step error:(NSError **)error
{
  double at = [step number: @"at"], seconds = [step number: @"seconds"];
  VEClip *still = nil;
  VECommand *command = [VEFilmEdits commandToFreezeAtTime: at seconds: seconds
    inProject: step.project still: &still error: error];
  if (command == nil)
    return nil;
  step.clipsMade = @[ still.uniqueID ];
  step.text = [NSString stringWithFormat: @"Holds the picture at %@ for %@.",
                        VESeconds(at), VESeconds(seconds)];
  return command;
}

+ (VECommand *)flipForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil || ![step checkPicture: clips error: error])
    return nil;
  BOOL across = [step has: @"horizontal"], over = [step has: @"vertical"];
  BOOL horizontal = [step flag: @"horizontal"];
  BOOL vertical = [step flag: @"vertical"];
  if (!across && !over)
    VERefuse(@"Say \"horizontal\", \"vertical\" or both, each true for "
             @"mirrored and false for as recorded.");
  NSMutableArray *how = [NSMutableArray array];
  if (across)
    [how addObject: horizontal ? @"mirrored left to right"
                               : @"not mirrored left to right"];
  if (over)
    [how addObject: vertical ? @"turned upside down" : @"not upside down"];
  NSString *text = [how componentsJoinedByString: @" and "];
  [step sayOfClips: clips
               one: [NSString stringWithFormat: @"is %@.", text]
              many: [NSString stringWithFormat: @"are %@.", text]];
  return [step changeClips: clips name: _(@"Flip") mutation: ^(VEClip *clip) {
    if (across)
      clip.flipHorizontal = horizontal;
    if (over)
      clip.flipVertical = vertical;
  }];
}

+ (VECommand *)rotateForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil || ![step checkPicture: clips error: error])
    return nil;
  double degrees = [[step string: @"by"] doubleValue];
  [step sayOfClips: clips
    one: [NSString stringWithFormat: @"is turned %g degrees clockwise.",
                   degrees]
    many: [NSString stringWithFormat: @"are turned %g degrees clockwise.",
                    degrees]];
  return [step changeClips: clips name: _(@"Rotate")
                  mutation: ^(VEClip *clip) {
    [clip rotateBy: degrees];
  }];
}

+ (NSArray<VEAgentOperation *> *)speedOperations
{
  VEAgentParameter *(^several)(void) = ^{
    return [VEParameter(@"clips", VEAgentClips, @"The clips.") needed];
  };
  return @[
    VEOperation(@"setSpeed", @"Plays clips faster or slower. On the storyline "
      @"what comes later follows. The sound that was recorded with a clip "
      @"goes along when it lies within the clip; else a warning says so.", @[
        several(),
        [[VEParameter(@"speed", VEAgentNumber, @"How many times as fast as "
                      @"recorded: 2 is twice as fast, 0.5 is slow motion.")
          from: VESlowestSpeed to: VEFastestSpeed unit: nil] needed],
        VEParameter(@"keepPitch", VEAgentFlag, @"Whether voices keep their "
                    @"pitch; as it is when left out.") ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self speedForStep: step error: error];
      }),
    VEOperation(@"reverseClips", @"Plays clips backwards, or forwards again.",
      @[ several(),
         [VEParameter(@"reversed", VEAgentFlag, @"False for forwards.")
           otherwise: @YES] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self reverseForStep: step error: error];
      }),
    VEMakingOperation(@"freezeFrame", @"Holds the picture that the storyline "
      @"shows at a time; what comes later moves.", @[
        [VEParameter(@"at", VEAgentMoment, @"The moment to hold.") needed],
        [[VEParameter(@"seconds", VEAgentNumber, @"How long.")
          from: VEShortestClip to: VELongestStill unit: @"seconds"]
          otherwise: @2] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self freezeForStep: step error: error];
      }),
    VEOperation(@"flipClips", @"Mirrors the picture of clips.", @[
        several(),
        VEParameter(@"horizontal", VEAgentFlag, @"Left becomes right."),
        VEParameter(@"vertical", VEAgentFlag, @"Top becomes bottom.") ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self flipForStep: step error: error];
      }),
    VEOperation(@"rotateClips", @"Turns the picture of clips clockwise by "
      @"quarters, in addition to how it is turned already.", @[
        several(),
        [[VEParameter(@"by", VEAgentChoice, @"Degrees, clockwise.")
          choices: @[ @"90", @"180", @"270" ]] needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self rotateForStep: step error: error];
      }) ];
}

@end
