/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor+Operations.h"

#import "VEAgentNames.h"
#import "VEAgentSupport.h"
#import "VEEditingCommands.h"
#import "VEProject.h"
#import "VESetFormatCommand.h"
#import "VETrackStateCommand.h"

#include <math.h>

/* The least and the most pixels of the frame on one side, as in the dialog. */
static const double kSmallestSide = 64.0, kLargestSide = 8192.0;

@implementation VEAgentEditor (Project)

/* "The track A1" */
static NSString *Place(VETrack *track, VEAgentStep *step)
{
  return [@"The track " stringByAppendingString:
           [step.timeline nameForTrack: track]];
}

+ (VECommand *)trackForStep:(VEAgentStep *)step error:(NSError **)error
{
  VETrack *track = [step track: @"track" error: error];
  if (track == nil)
    return nil;
  BOOL mutes = [step has: @"muted"], muted = [step flag: @"muted"];
  BOOL solos = [step has: @"soloed"], soloed = [step flag: @"soloed"];
  BOOL gains = [step has: @"gain"], pans = [step has: @"pan"];
  BOOL hides = [step has: @"hidden"], hidden = [step flag: @"hidden"];
  double gain = [step number: @"gain"], pan = [step number: @"pan"];
  BOOL sounds = mutes || solos || gains || pans;
  if (!sounds && !hides)
    VERefuse(@"Say at least one of muted, soloed, hidden, gain and pan.");
  if (hides && track.kind == VETrackKindMusic)
    VERefuse(@"%@ has sound alone, which cannot be hidden.",
             Place(track, step));
  if (sounds && track.kind == VETrackKindTitles)
    VERefuse(@"%@ has titles, which make no sound.", Place(track, step));
  NSMutableArray<NSString *> *how = [NSMutableArray array];
  if (mutes)
    [how addObject: muted ? @"muted" : @"not muted"];
  if (solos)
    [how addObject: soloed ? @"solo" : @"not solo"];
  if (hides)
    [how addObject: hidden ? @"hidden" : @"shown"];
  if (gains)
    [how addObject: [NSString stringWithFormat: @"at a gain of %@",
                              VEPercent(gain)]];
  if (pans)
    [how addObject: pan == 0.0 ? @"in the middle between the speakers"
      : [NSString stringWithFormat: @"panned %@ to the %@",
           VEPercent(fabs(pan)), pan < 0.0 ? @"left" : @"right"]];
  step.text = [NSString stringWithFormat: @"%@ is %@.", Place(track, step),
                        [how componentsJoinedByString: @", "]];
  return [[[VETrackStateCommand alloc] initWithTimeline: step.timeline
    trackID: track.uniqueID name: _(@"Change Track")
    mutation: ^(VETrack *changed) {
      if (mutes)
        changed.muted = muted;
      if (solos)
        changed.soloed = soloed;
      if (hides)
        changed.hidden = hidden;
      if (gains)
        changed.gain = gain;
      if (pans)
        changed.pan = pan;
    }] autorelease];
}

+ (VECommand *)addTrackForStep:(VEAgentStep *)step error:(NSError **)error
{
  (void)error;
  VETrackKind kind = VETrackKindOverlay;
  VEAgentTrackKindFromName([step string: @"kind"], &kind);
  VETimeline *timeline = step.timeline;
  NSSet<NSString *> *before =
    [NSSet setWithArray: [timeline.tracks valueForKey: @"uniqueID"]];
  step.text = @"Adds a track.";
  step.afterwards = ^BOOL(NSError **problem) {
    (void)problem;
    for (VETrack *track in timeline.tracks)
      if (![before containsObject: track.uniqueID])
        {
          step.tracksMade = @[ track.uniqueID ];
          step.text = [NSString stringWithFormat: @"Adds the track %@.",
                                [timeline nameForTrack: track]];
        }
    return YES;
  };
  return [[[VEAddTrackCommand alloc] initWithTimeline: timeline kind: kind
    mediaType: kind == VETrackKindMusic ? VETrackMediaTypeAudio
                                        : VETrackMediaTypeVideo] autorelease];
}

+ (VECommand *)removeTrackForStep:(VEAgentStep *)step error:(NSError **)error
{
  VETrack *track = [step track: @"track" error: error];
  if (track == nil)
    return nil;
  if (![step.timeline canRemoveTrack: track])
    VERefuse(@"%@ is the last of its kind and has to stay.",
             Place(track, step));
  step.text = [NSString stringWithFormat: @"%@ goes, with %@ on it.",
    Place(track, step), VECount([track.clips count], @"clip")];
  return [[[VERemoveTrackCommand alloc] initWithTimeline: step.timeline
                                                 trackID: track.uniqueID]
           autorelease];
}

+ (VECommand *)formatForStep:(VEAgentStep *)step error:(NSError **)error
{
  BOOL size = [step has: @"width"] || [step has: @"height"];
  BOOL rate = [step has: @"fps"];
  if (size && (![step has: @"width"] || ![step has: @"height"]))
    VERefuse(@"width and height belong together.");
  if (!size && !rate)
    VERefuse(@"Say width and height, fps, or all of them.");
  NSInteger width = [step integer: @"width"];
  NSInteger height = [step integer: @"height"];
  if (width % 2 != 0 || height % 2 != 0)
    VERefuse(@"width and height have to be even numbers, not %ld x %ld.",
             (long)width, (long)height);
  double fps = [step number: @"fps"];
  NSMutableArray<NSString *> *how = [NSMutableArray array];
  if (size)
    [how addObject: [NSString stringWithFormat: @"%ld x %ld pixels",
                              (long)width, (long)height]];
  if (rate)
    [how addObject: [NSString stringWithFormat: @"%@ fps",
                              VEAgentNumberText(fps, 3)]];
  step.text = [NSString stringWithFormat: @"The film has %@.",
                        [how componentsJoinedByString: @" at "]];
  return [[[VESetFormatCommand alloc] initWithProject: step.project
    frameSize: size ? NSMakeSize(width, height) : NSZeroSize
          fps: rate ? fps : 0.0
         name: size ? _(@"Frame Size") : _(@"Frame Rate")] autorelease];
}

+ (NSArray<VEAgentOperation *> *)projectOperations
{
  VEAgentParameter *(^track)(void) = ^{
    return [VEParameter(@"track", VEAgentTrack, @"The track, by its id or by "
                        @"its name, such as \"A1\".") needed];
  };
  VEAgentParameter *(^side)(NSString *, NSString *) =
    ^(NSString *name, NSString *what) {
      return [VEParameter(name, VEAgentInteger, what)
               from: kSmallestSide to: kLargestSide unit: @"pixels"];
    };
  return @[
    VEOperation(@"setTrack", @"What a track does to the sound and the "
      @"picture of all clips on it.", @[
        track(),
        [VEParameter(@"muted", VEAgentFlag, @"Whether the track is silent, "
                     @"in the exported film too.") otherwise: @NO],
        [VEParameter(@"hidden", VEAgentFlag, @"Whether the pictures or "
                     @"titles of the track are left out of the film. Its "
                     @"sound stays.") otherwise: @NO],
        [VEParameter(@"soloed", VEAgentFlag, @"Whether only this track and "
                     @"others set to solo are heard.") otherwise: @NO],
        [[VEParameter(@"gain", VEAgentNumber, @"On top of the volume of each "
                      @"clip; 1 leaves it as it is.")
          from: 0.0 to: 2.0 unit: nil] otherwise: @1],
        [[VEParameter(@"pan", VEAgentNumber, @"-1 is left, 0 the middle, 1 "
                      @"right.") from: -1.0 to: 1.0 unit: nil]
          otherwise: @0] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self trackForStep: step error: error];
      }),
    VEMakingOperation(@"addTrack", @"Adds an empty track.", @[
        [[VEParameter(@"kind", VEAgentChoice, @"What lies on it.")
          choices: @[ @"overlay", @"music", @"titles" ]] needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self addTrackForStep: step error: error];
      }),
    VEOperation(@"removeTrack", @"Removes a track and all clips on it. The "
      @"storyline and the last track of a kind stay.", @[ track() ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self removeTrackForStep: step error: error];
      }),
    VEOperation(@"setFormat", @"The frame size and the frame rate of the "
      @"film. Titles, zooms and effects are adapted to another size.", @[
        side(@"width", @"An even number."), side(@"height", @"An even number."),
        [VEParameter(@"fps", VEAgentNumber, @"Pictures in a second, best those "
                     @"of the camera: 24, 25, 30, 50 or 60.")
          from: 1.0 to: 240.0 unit: nil] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self formatForStep: step error: error];
      }) ];
}

@end
