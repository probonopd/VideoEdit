/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor+Operations.h"

#import "VEAgentNames.h"
#import "VEAgentSupport.h"
#import "VEClip+Effects.h"
#import "VEClip+Frame.h"
#import "VEFilmEdits.h"
#import "VEMediaFeatures.h"
#import "VEProject+Clips.h"

@implementation VEAgentEditor (Picture)

+ (NSArray<VEClip *> *)picturesOfStep:(VEAgentStep *)step
                                error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  return clips != nil && [step checkPicture: clips error: error] ? clips : nil;
}

/* A title has its place in its own look. */
+ (BOOL)checkPlaceable:(NSArray<VEClip *> *)clips step:(VEAgentStep *)step
                 error:(NSError **)error
{
  for (VEClip *clip in clips)
    if (clip.isTitleClip)
      VERefuse(@"%@ is a title. Its place and size are set with editTitle: x, "
               @"y and size.", [step placeOfClip: clip]);
  return YES;
}

+ (BOOL)checkValue:(double)value ofKeyedProperty:(NSString *)property
            ofClip:(VEClip *)clip step:(VEAgentStep *)step
             error:(NSError **)error
{
  NSSize reach = [step.project reachOfClip: clip];
  double least = 0.0, most = 1.0;
  if ([property isEqualToString: @"scale"])
    least = 0.1, most = 4.0;
  else if ([property isEqualToString: @"positionX"])
    least = -reach.width, most = reach.width;
  else if ([property isEqualToString: @"positionY"])
    least = -reach.height, most = reach.height;
  else if ([property isEqualToString: @"rotation"])
    least = -180.0, most = 180.0;
  else if ([property isEqualToString: @"volume"])
    most = 2.0;
  if (value < least - 1e-9 || value > most + 1e-9)
    VERefuse(@"%@ of %@ has to be from %@ to %@, not %@.", property,
             [step placeOfClip: clip], VEAgentNumberText(least, 2),
             VEAgentNumberText(most, 2), VEAgentNumberText(value, 4));
  return YES;
}

+ (VECommand *)transformForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [self picturesOfStep: step error: error];
  if (clips == nil || ![self checkPlaceable: clips step: step error: error])
    return nil;
  NSDictionary *words = @{ @"scale": @"scale %@", @"positionX": @"%@ px to the "
    @"right of the middle", @"positionY": @"%@ px below the middle",
    @"rotation": @"rotated by %@ degrees" };
  NSMutableDictionary<NSString *, NSNumber *> *values =
    [NSMutableDictionary dictionary];
  NSMutableArray<NSString *> *how = [NSMutableArray array];
  for (NSString *property in @[ @"scale", @"positionX", @"positionY",
                                @"rotation" ])
    if ([step has: property])
      {
        double value = [step number: property];
        for (VEClip *clip in clips)
          if (![self checkValue: value ofKeyedProperty: property ofClip: clip
                           step: step error: error])
            return nil;
        values[property] = @(value);
        [how addObject: [NSString stringWithFormat: words[property],
          [property isEqualToString: @"scale"] ? VEPercent(value)
                                       : VEAgentNumberText(value, 2)]];
      }
  if ([values count] == 0)
    VERefuse(@"Say at least one of scale, positionX, positionY and rotation.");
  NSString *text = [NSString stringWithFormat: @"%@ all the time.",
                             [how componentsJoinedByString: @", "]];
  [step sayOfClips: clips one: [@"is shown at " stringByAppendingString: text]
              many: [@"are shown at " stringByAppendingString: text]];
  return [step changeClips: clips name: _(@"Transform")
                  mutation: ^(VEClip *clip) {
    for (NSString *property in values)
      [clip setValue: [values[property] doubleValue]
     ofKeyedProperty: property];
  }];
}

+ (VECommand *)opacityForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [self picturesOfStep: step error: error];
  if (clips == nil)
    return nil;
  double opacity = [step number: @"opacity"];
  NSString *how = [NSString stringWithFormat: @"%@ opaque all the time.",
                            VEPercent(opacity)];
  [step sayOfClips: clips one: [@"is " stringByAppendingString: how]
              many: [@"are " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Set Opacity")
                  mutation: ^(VEClip *clip) {
    [clip setValue: opacity ofKeyedProperty: @"opacity"];
  }];
}

+ (VECommand *)blendForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [self picturesOfStep: step error: error];
  if (clips == nil)
    return nil;
  for (VEClip *clip in clips)
    if ([step.timeline trackContainingClipID: clip.uniqueID].kind
          != VETrackKindOverlay)
      VERefuse(@"%@ has nothing below it to blend with. Blend modes are for "
               @"clips on overlay tracks: V2 and above.",
               [step placeOfClip: clip]);
  VEBlendMode mode = VEBlendModeNormal;
  VEAgentBlendFromName([step string: @"mode"], &mode);
  NSString *how = [NSString stringWithFormat: @"the blend mode %@.",
                            [step string: @"mode"]];
  [step sayOfClips: clips one: [@"has " stringByAppendingString: how]
              many: [@"have " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Blend Mode")
                  mutation: ^(VEClip *clip) { clip.blendMode = mode; }];
}

+ (VECommand *)cropForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [self picturesOfStep: step error: error];
  if (clips == nil)
    return nil;
  double left = [step number: @"left"], right = [step number: @"right"];
  double top = [step number: @"top"], bottom = [step number: @"bottom"];
  if (left + right >= 100.0 || top + bottom >= 100.0)
    VERefuse(@"Nothing would be left of the picture: left and right together, "
             @"and top and bottom together, have to be less than 100 "
             @"percent.");
  NSString *how = left + right + top + bottom <= 0.0 ? @"not cropped."
    : [NSString stringWithFormat: @"cropped by %@ %% at the left, %@ %% at "
        @"the top, %@ %% at the right and %@ %% at the bottom.",
        VEAgentNumberText(left, 1), VEAgentNumberText(top, 1),
        VEAgentNumberText(right, 1), VEAgentNumberText(bottom, 1)];
  [step sayOfClips: clips one: [@"is " stringByAppendingString: how]
              many: [@"are " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Crop") mutation: ^(VEClip *clip) {
    [clip cropLeft: left top: top right: right bottom: bottom];
  }];
}

+ (VECommand *)conformForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [self picturesOfStep: step error: error];
  if (clips == nil)
    return nil;
  BOOL fills = [[step string: @"mode"] isEqualToString: @"fill"];
  for (VEClip *clip in clips)
    {
      if (![step.project hasOtherShape: clip])
        VERefuse(@"%@ has the proportions of the film and fills it already.",
                 [step placeOfClip: clip]);
      if (!fills && !VEAutoMotionPresetIsNoOp(clip.autoMotionPreset))
        VERefuse(@"%@ has a motion, which always fills the frame. Take it "
                 @"away with setMotion first.", [step placeOfClip: clip]);
    }
  NSString *how = fills ? @"the whole frame, with the rest cut off."
                        : @"the frame as far as all of it can be seen.";
  [step sayOfClips: clips one: [@"fills " stringByAppendingString: how]
              many: [@"fill " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Spatial Conform")
                  mutation: ^(VEClip *clip) { clip.fillsFrame = fills; }];
}

+ (VECommand *)motionForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [self picturesOfStep: step error: error];
  if (clips == nil)
    return nil;
  for (VEClip *clip in clips)
    if (![step.project isStill: clip])
      VERefuse(@"%@ moves by itself. A motion is for photos, titles and held "
               @"pictures; use zoomToArea or setKeyframes for a video.",
               [step placeOfClip: clip]);
  VEAutoMotionPreset motion = VEAutoMotionPresetNone;
  VEAgentMotionFromName([step string: @"motion"], &motion);
  NSString *how = [NSString stringWithFormat: @"the motion %@.",
                            [step string: @"motion"]];
  [step sayOfClips: clips one: [@"has " stringByAppendingString: how]
              many: [@"have " stringByAppendingString: how]];
  return [step changeClips: clips name: _(@"Motion")
                  mutation: ^(VEClip *clip) {
    clip.autoMotionPreset = motion;
  }];
}

+ (VECommand *)stabilizationForStep:(VEAgentStep *)step
                              error:(NSError **)error
{
  NSArray<VEClip *> *clips = [self picturesOfStep: step error: error];
  if (clips == nil || ![step checkMoving: clips error: error])
    return nil;
  BOOL on = [step flag: @"on"];
  if (on && ![VEMediaFeatures canStabilize])
    VERefuse(@"This system has no filter for Stabilization.");
  [step sayOfClips: clips one: on ? @"is stabilized." : @"is not stabilized."
              many: on ? @"are stabilized." : @"are not stabilized."];
  return [step changeClips: clips name: _(@"Stabilization")
                  mutation: ^(VEClip *clip) {
    clip.stabilizationEnabled = on;
  }];
}

+ (VECommand *)hideForStep:(VEAgentStep *)step error:(NSError **)error
{
  VEClip *clip = [step clip: @"clip" error: error];
  if (clip == nil || ![step checkPicture: @[ clip ] error: error])
    return nil;
  double from = [step has: @"from"] ? [step number: @"from"]
                                    : clip.timelineStart;
  double to = [step has: @"to"] ? [step number: @"to"] : clip.timelineEnd;
  VECommand *command = [VEFilmEdits commandToHideArea: [step area: @"area"]
    ofClip: clip from: from to: to inProject: step.project error: error];
  if (command == nil)
    return nil;
  [step sayOfClips: @[ clip ]
    one: [NSString stringWithFormat: @"is hidden behind a mosaic in the area "
      @"from %@ to %@.", VESeconds(from), VESeconds(to)] many: @""];
  step.afterwards = ^BOOL(NSError **problem) {
    (void)problem;
    NSArray<NSString *> *behind = [step clipsSinceThen];
    if ([behind count] > 0)
      step.facts[@"partsBehindCuts"] = behind;
    return YES;
  };
  return command;
}

+ (NSArray<VEAgentOperation *> *)pictureOperations
{
  VEAgentParameter *(^several)(void) = ^{
    return [VEParameter(@"clips", VEAgentClips, @"The clips.") needed];
  };
  VEAgentParameter *(^side)(NSString *) = ^(NSString *name) {
    return [[VEParameter(name, VEAgentNumber, [NSString stringWithFormat:
      @"How much is cut off at the %@.", name])
        from: 0.0 to: 100.0 unit: @"percent of the picture"] otherwise: @0];
  };
  return @[
    VEOperation(@"setTransform", @"The size, place and rotation of the "
      @"picture for the whole clip, for a picture in picture for example; "
      @"what is not said stays. Keyframes of what is said go.", @[
        several(),
        [VEParameter(@"scale", VEAgentNumber, @"1 fits the frame, 0.5 is half "
                     @"as wide and high.") from: 0.1 to: 4.0 unit: nil],
        VEParameter(@"positionX", VEAgentNumber, @"How far the picture is "
                    @"moved to the right, in pixels of the film; negative is "
                    @"to the left. A quarter of the frame's width puts a clip "
                    @"of scale 0.5 at the right edge."),
        VEParameter(@"positionY", VEAgentNumber, @"How far it is moved down, "
                    @"in pixels of the film; negative is up."),
        [VEParameter(@"rotation", VEAgentNumber, @"Clockwise around the "
                     @"center.") from: -180.0 to: 180.0 unit: @"degrees"] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self transformForStep: step error: error];
      }),
    VEOperation(@"setOpacity", @"One opacity for the whole clip; its opacity "
      @"keyframes go.", @[
        several(),
        [[VEParameter(@"opacity", VEAgentNumber, @"1 hides what is below, 0 "
                      @"is invisible.") from: 0.0 to: 1.0 unit: nil] needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self opacityForStep: step error: error];
      }),
    VEOperation(@"setBlendMode", @"How the colors of clips on an overlay "
      @"track are combined with what is below.", @[
        several(),
        [[VEParameter(@"mode", VEAgentChoice, @"Multiply darkens, screen "
                      @"brightens and drops black.")
          choices: VEAgentBlendNames()] needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self blendForStep: step error: error];
      }),
    VEOperation(@"cropClips", @"Cuts off the sides of the picture; all 0 "
      @"shows it all again.", @[
        several(), side(@"left"), side(@"top"), side(@"right"),
        side(@"bottom") ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self cropForStep: step error: error];
      }),
    VEOperation(@"setSpatialConform", @"How a picture with other proportions "
      @"than the film is shown.", @[
        several(),
        [[VEParameter(@"mode", VEAgentChoice, @"Fit shows all of it with "
                      @"black beside it, fill covers the frame and cuts off "
                      @"the rest.") choices: @[ @"fit", @"fill" ]] needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self conformForStep: step error: error];
      }),
    VEOperation(@"setMotion", @"A slow movement over the whole length of a "
      @"photo, a title or a held picture (Pan and Zoom).", @[
        several(),
        [[VEParameter(@"motion", VEAgentChoice, @"Which one.")
          choices: VEAgentMotionNames()] needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self motionForStep: step error: error];
      }),
    VEOperation(@"setStabilization", @"Evens out the shake of a handheld "
      @"camera.", @[
        several(),
        [VEParameter(@"on", VEAgentFlag, @"False for as recorded.")
          otherwise: @YES] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self stabilizationForStep: step error: error];
      }),
    VEOperation(@"hideArea", @"Makes an area unreadable with a mosaic, such "
      @"as a name or a password, in the whole clip or for a time; the clip is "
      @"cut where that begins and ends. The media file still shows it.", @[
        [VEParameter(@"clip", VEAgentClip, @"The video or photo.") needed],
        [VEParameter(@"area", VEAgentArea, @"What to hide, as parts of the "
                     @"frame from its top left, as it is seen at the "
                     @"beginning of that time.") needed],
        VEParameter(@"from", VEAgentMoment, @"When it begins; with the clip "
                    @"when left out."),
        VEParameter(@"to", VEAgentMoment, @"When it ends; with the clip when "
                    @"left out.") ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self hideForStep: step error: error];
      }) ];
}

@end
