/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor+Operations.h"

#import "VEAddRecordingCommand.h"
#import "VEAgentSupport.h"
#import "VEClickZoom.h"
#import "VEClip+Edits.h"
#import "VEClip+Keystrokes.h"
#import "VEClip+Zoom.h"
#import "VEFilmEdits.h"
#import "VEInputEvents.h"
#import "VEProject+Clips.h"

#include <math.h>

static const double kSame = 1e-6;
/* A zoom takes this long to get there, and as long to come back. */
static const double kWay = 0.5;
static const double kShortestStay = 0.5;
static const double kLargestZoom = 10.0;

@implementation VEAgentEditor (Recordings)

#pragma mark - Waiting and pauses

+ (VECommand *)shortenForStep:(VEAgentStep *)step
                       ranges:(NSArray<NSArray<NSNumber *> *> *)ranges
                         clip:(VEClip *)clip speed:(double)speed
                         fade:(double)fade voices:(BOOL)cutsVoices
                        error:(NSError **)error
{
  NSArray *given = [step list: @"ranges"];
  if ([ranges count] == 0)
    VERefuse(@"None of the ranges is longer than what stays of it.");
  VETrack *track = [step.timeline trackContainingClipID: clip.uniqueID];
  /* A voice that was recorded for itself leads, and all else goes along. */
  BOOL voice = cutsVoices && track.kind == VETrackKindMusic;
  VECommand *command = voice
    ? [VEFilmEdits commandToCutRanges: ranges ofSound: clip soundFade: fade
                            inProject: step.project error: error]
    : [VEFilmEdits commandToShortenRanges: ranges ofClip: clip speed: speed
                                soundFade: fade inProject: step.project
                                    error: error];
  if (command == nil)
    return nil;
  double length = 0.0;
  for (NSArray<NSNumber *> *range in ranges)
    length += [range[1] doubleValue] - [range[0] doubleValue];
  NSUInteger kept = [given count] - [ranges count];
  NSUInteger count = [ranges count];
  NSString *place = [step placeOfClip: clip];
  double before = [step.timeline totalDuration];
  step.afterwards = ^BOOL(NSError **problem) {
    (void)problem;
    step.clipsMade = [step clipsSinceThen];
    double gone = before - [step.timeline totalDuration];
    step.text = [NSString stringWithFormat: @"%@ %@ of %@ (%@); the film gets "
      @"%@ shorter.%@%@", speed > 0.0 ? @"Speeds up" : @"Cuts",
      VECount(count, @"range"), place, VESeconds(length), VESeconds(gone),
      voice ? @" The same is cut out of all other tracks: pictures, music, "
        @"titles and subtitles." : @"",
      kept == 0 ? @"" : [NSString stringWithFormat: @" %@ not longer than "
        @"what stays, and left alone.", kept == 1 ? @"1 range is"
          : [NSString stringWithFormat: @"%lu ranges are",
                      (unsigned long)kept]]];
    step.facts[@"rangesLeftAlone"] = @(kept);
    return YES;
  };
  return command;
}

+ (VECommand *)waitingForStep:(VEAgentStep *)step error:(NSError **)error
{
  VEClip *clip = [step clip: @"clip" error: error];
  if (clip == nil)
    return nil;
  BOOL quick = [[step string: @"method"] isEqualToString: @"speedUp"];
  if ([step has: @"speed"] && !quick)
    VERefuse(@"\"speed\" is for the method \"speedUp\".");
  double rest = [step number: @"rest"] / 2.0;
  return [self shortenForStep: step
    ranges: [VEFilmEdits ranges: [step list: @"ranges"] leavingAtStart: rest
                          atEnd: rest]
    clip: clip speed: quick ? [step number: @"speed"] : 0.0 fade: 0.0
    voices: NO error: error];
}

+ (VECommand *)pausesForStep:(VEAgentStep *)step error:(NSError **)error
{
  VEClip *clip = [step clip: @"clip" error: error];
  if (clip == nil)
    return nil;
  double fps = step.project.settings.fps;
  double fade = [step number: @"fade"];
  /* The volume is set for each frame. */
  double shortest = ceil(2.0 / fps * 1000.0) / 1000.0;
  if (fade > 0.0 && fade < shortest - kSame)
    VERefuse(@"A fade needs two frames, which is %@ s at %g frames per second, "
             @"or 0 for none.", VEAgentNumberText(shortest, 3), fps);
  return [self shortenForStep: step
    ranges: [VEFilmEdits ranges: [step list: @"ranges"]
                 leavingAtStart: [step number: @"after"]
                          atEnd: [step number: @"before"]]
    clip: clip speed: 0.0 fade: fade voices: YES error: error];
}

#pragma mark - Zooms

/* A video or a photo, which are what a zoom goes into. */
+ (VEClip *)clipToZoomForStep:(VEAgentStep *)step error:(NSError **)error
{
  VEClip *clip = [step clip: @"clip" error: error];
  if (clip == nil || ![step checkPicture: @[ clip ] error: error])
    return nil;
  if (clip.isTitleClip)
    VERefuse(@"%@ is a title, and titles are not zoomed.",
             [step placeOfClip: clip]);
  return clip;
}

+ (VECommand *)zoomForStep:(VEAgentStep *)step error:(NSError **)error
{
  VEClip *clip = [self clipToZoomForStep: step error: error];
  if (clip == nil)
    return nil;
  double at = [step number: @"at"], seconds = [step number: @"seconds"];
  NSRect area = [step area: @"area"];
  if (at < clip.timelineStart - kSame || at >= clip.timelineEnd)
    VERefuse(@"%@ lasts until %@, and %@ is not in it.",
             [step placeOfClip: clip], VESeconds(clip.timelineEnd),
             VESeconds(at));
  double longest = clip.timelineEnd - at - 2.0 * kWay;
  if (longest < kShortestStay - kSame)
    VERefuse(@"A zoom needs 1.5 s, half a second each to get there, to be seen "
             @"and to come back, and the clip ends at %@.",
             VESeconds(clip.timelineEnd));
  if (seconds > longest + kSame)
    VERefuse(@"The clip ends at %@, so the area can be shown for %@ and not "
             @"%@.", VESeconds(clip.timelineEnd), VESeconds(longest),
             VESeconds(seconds));
  double factor = 1.0 / MAX(NSWidth(area), NSHeight(area));
  if (factor > kLargestZoom + kSame)
    VERefuse(@"The area would be enlarged %@ times, and 10 times is the most: "
             @"its width or its height has to be 0.1 or more.",
             VEAgentNumberText(factor, 1));
  NSSize frame = step.frameSize;
  step.text = [NSString stringWithFormat: @"Zooms %@ to %@ times its size at "
    @"%@ for %@.", [step placeOfClip: clip], VEAgentNumberText(factor, 2),
    VESeconds(at), VESeconds(seconds)];
  return [step changeClips: @[ clip ] name: _(@"Zoom to Area")
                  mutation: ^(VEClip *changed) {
    [changed zoomToArea: area atTime: at forSeconds: seconds
              frameSize: frame];
  }];
}

+ (VECommand *)removeZoomForStep:(VEAgentStep *)step error:(NSError **)error
{
  VEClip *clip = [step clip: @"clip" error: error];
  if (clip == nil)
    return nil;
  double at = [step number: @"at"];
  if (at < clip.timelineStart - kSame || at > clip.timelineEnd + kSame
      || ![clip hasZoomAtTime: at])
    VERefuse(@"%@ is not zoomed at %@.", [step placeOfClip: clip],
             VESeconds(at));
  step.text = [NSString stringWithFormat: @"Removes the zoom of %@ at %@.",
                        [step placeOfClip: clip], VESeconds(at)];
  return [step changeClips: @[ clip ] name: _(@"Remove Zoom")
                  mutation: ^(VEClip *changed) {
    [changed removeZoomAtTime: at];
  }];
}

/* The clicks and shortcuts, or an error that says where they come from. */
+ (VEInputEvents *)eventsOfClip:(VEClip *)clip step:(VEAgentStep *)step
                          error:(NSError **)error
{
  VEInputEvents *events = [step.project eventsOfClip: clip];
  if (events == nil)
    VERefuse(@"Nothing is known about clicks and shortcuts in %@. They are "
             @"kept for screen recordings that were made with VideoEdit.",
             [step placeOfClip: clip]);
  return events;
}

+ (VECommand *)clicksForStep:(VEAgentStep *)step error:(NSError **)error
{
  VEClip *clip = [self clipToZoomForStep: step error: error];
  VEInputEvents *events = clip == nil ? nil
    : [self eventsOfClip: clip step: step error: error];
  if (events == nil)
    return nil;
  NSSize frame = step.frameSize;
  double factor = [step number: @"factor"];
  NSArray<VEClickZoom *> *zooms = [VEClickZoom zoomsForClip: clip
    events: events factor: factor frameSize: frame];
  if ([zooms count] == 0)
    VERefuse(@"There is no click without a zoom in %@.",
             [step placeOfClip: clip]);
  NSMutableArray<VEClickZoom *> *chosen = [NSMutableArray array];
  for (NSNumber *number in [step list: @"zooms"])
    {
      NSUInteger index = [number unsignedIntegerValue];
      if (index > [zooms count])
        VERefuse(@"The clip can have %@, so \"zooms\" cannot have %lu in it.",
                 VECount([zooms count], @"zoom"), (unsigned long)index);
      if (![chosen containsObject: zooms[index - 1]])
        [chosen addObject: zooms[index - 1]];
    }
  if (![step has: @"zooms"])
    [chosen setArray: zooms];

  NSMutableArray *list = [NSMutableArray array];
  for (VEClickZoom *zoom in zooms)
    [list addObject: @{ @"number": @([list count] + 1),
                        @"at": VEAgentRounded(zoom.time, 3),
                        @"seconds": VEAgentRounded(zoom.seconds, 3),
                        @"clicks": @(zoom.clicks),
                        @"added": [NSNumber numberWithBool:
                          [chosen containsObject: zoom]] }];
  step.facts[@"zooms"] = list;
  step.text = [NSString stringWithFormat:
    @"Zooms %@ to %@ times its size at %@.", [step placeOfClip: clip],
    VEAgentNumberText(factor, 2), VECount([chosen count], @"click")];
  return [step changeClips: @[ clip ] name: _(@"Zoom to Clicks")
                  mutation: ^(VEClip *changed) {
    for (VEClickZoom *zoom in chosen)
      [changed zoomToArea: zoom.area atTime: zoom.time
               forSeconds: zoom.seconds frameSize: frame];
  }];
}

+ (VECommand *)captionsForStep:(VEAgentStep *)step error:(NSError **)error
{
  VEClip *clip = [step clip: @"clip" error: error];
  VEInputEvents *events = clip == nil ? nil
    : [self eventsOfClip: clip step: step error: error];
  if (events == nil)
    return nil;
  VETimeline *timeline = step.timeline;
  for (VETrack *track in timeline.tracks)
    if (track.kind == VETrackKindTitles)
      for (VEClip *other in track.clips)
        if ([other isKeystrokeCaption]
            && other.timelineStart < clip.timelineEnd
            && other.timelineEnd > clip.timelineStart)
          VERefuse(@"%@ has captions for its shortcuts already. Delete them "
                   @"first to have them made again.",
                   [step placeOfClip: clip]);
  NSArray<VEClip *> *captions = [clip keystrokeCaptionsFromEvents: events
    frameHeight: step.frameSize.height];
  if ([captions count] == 0)
    VERefuse(@"No shortcuts were pressed in %@.", [step placeOfClip: clip]);
  step.clipsMade = [captions valueForKey: @"uniqueID"];
  step.text = [NSString stringWithFormat: @"Shows %@ over %@.",
    VECount([captions count], @"shortcut"), [step placeOfClip: clip]];
  return [[[VEAddCaptionsCommand alloc] initWithTimeline: timeline
                                                captions: captions]
           autorelease];
}

#pragma mark - The table

+ (NSArray<VEAgentOperation *> *)recordingOperations
{
  VEAgentParameter *(^one)(void) = ^{
    return [VEParameter(@"clip", VEAgentClip, @"The clip of the storyline.")
             needed];
  };
  VEAgentParameter *(^ranges)(NSString *) = ^(NSString *what) {
    return [VEParameter(@"ranges", VEAgentRanges, what) needed];
  };
  return @[
    VEMakingOperation(@"shortenWaiting", @"Cuts parts out of a clip of the "
      @"storyline in which nothing happens, or lets them pass quickly and "
      @"silently. The sounds that were recorded with it and what comes later "
      @"on other tracks follow.", @[
        one(),
        ranges(@"Pairs of times in the film in which nothing happens, as "
               @"\"analyze\" finds them, in order."),
        [[VEParameter(@"method", VEAgentChoice, @"Cut the waiting, or speed "
                      @"it up so that one sees that time went by.")
          choices: @[ @"cut", @"speedUp" ]] otherwise: @"cut"],
        [[VEParameter(@"speed", VEAgentNumber, @"How many times as fast, for "
                      @"\"speedUp\".")
          from: 1.1 to: VEFastestSpeed unit: nil] otherwise: @8],
        [[VEParameter(@"rest", VEAgentNumber, @"How much of each range stays "
                      @"as it is, half at its beginning and half at its end.")
          from: 0.0 to: 60.0 unit: @"seconds"] otherwise: @0] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self waitingForStep: step error: error];
      }),
    VEMakingOperation(@"cutPauses", @"Cuts pauses in speech, or any other "
      @"ranges, out of a clip of the storyline and out of the sounds that "
      @"were recorded with it; music goes on under the cuts. Out of a voice "
      @"on a sound track they are cut together with everything on all other "
      @"tracks at these times, music too. Some room stays around the words, "
      @"and short fades of the sound keep the cuts from clicking.", @[
        one(),
        ranges(@"Pairs of times in the film between which nobody speaks, as "
               @"\"analyze\" finds them, in order."),
        [[VEParameter(@"after", VEAgentNumber, @"How much of the pause stays "
                      @"after the last word.")
          from: 0.0 to: 10.0 unit: @"seconds"] otherwise: @0.15],
        [[VEParameter(@"before", VEAgentNumber, @"How much of the pause stays "
                      @"before the next word.")
          from: 0.0 to: 10.0 unit: @"seconds"] otherwise: @0.15],
        [[VEParameter(@"fade", VEAgentNumber, @"How long the sound fades on "
                      @"both sides of a cut: two frames or more, or 0.")
          from: 0.0 to: 1.0 unit: @"seconds"] otherwise: @0.1] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self pausesForStep: step error: error];
      }),
    VEOperation(@"zoomToArea", @"Makes a part of the frame fill it for some "
      @"time, with half a second to get there and half a second back.", @[
        [VEParameter(@"clip", VEAgentClip, @"The video or photo.") needed],
        [VEParameter(@"at", VEAgentMoment, @"When the zoom begins.") needed],
        [VEParameter(@"area", VEAgentArea, @"What to show, as parts of the "
                     @"frame from its top left, as it is seen at that time.")
          needed],
        [[VEParameter(@"seconds", VEAgentNumber, @"How long the area is "
                      @"shown, not counting the ways there and back.")
          from: kShortestStay to: VELongestStill unit: @"seconds"]
          otherwise: @3] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self zoomForStep: step error: error];
      }),
    VEOperation(@"removeZoom", @"Takes the zoom at a time out of a clip.", @[
        [VEParameter(@"clip", VEAgentClip, @"The clip.") needed],
        [VEParameter(@"at", VEAgentMoment, @"A time in the zoom.") needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self removeZoomForStep: step error: error];
      }),
    VEOperation(@"zoomToClicks", @"Zooms a screen recording to where the "
      @"mouse was clicked. Clicks that are close together share a zoom. A "
      @"dry run lists the zooms with their numbers.", @[
        [VEParameter(@"clip", VEAgentClip, @"The screen recording.") needed],
        [[VEParameter(@"factor", VEAgentNumber, @"How much is enlarged.")
          from: 1.1 to: kLargestZoom unit: @"times"] otherwise: @2],
        [VEParameter(@"zooms", VEAgentIntegers, @"The numbers of the zooms to "
                     @"make; all when left out.")
          from: 1 to: 1e6 unit: nil] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self clicksForStep: step error: error];
      }),
    VEMakingOperation(@"addKeystrokeCaptions", @"Shows the shortcuts that "
      @"were pressed during a screen recording as captions on a title track "
      @"of their own.", @[
        [VEParameter(@"clip", VEAgentClip, @"The screen recording.")
          needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self captionsForStep: step error: error];
      }) ];
}

@end
