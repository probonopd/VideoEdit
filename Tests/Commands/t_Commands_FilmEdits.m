/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Edits for clips and times that are given: opening the storyline at a
 * time, holding a picture, transitions with a border, cutting pauses and
 * hiding a part of the picture for some time. */

#import <Foundation/Foundation.h>
#include <math.h>
#import "Testing.h"
#import "VEAddSoundCommand.h"
#import "VEBatchCommand.h"
#import "VEClip+Edits.h"
#import "VEClip.h"
#import "VEEditingCommands.h"
#import "VEFilmEdits.h"
#import "VEProject.h"
#import "VEProject+Clips.h"
#import "VEShortenWaitingCommand.h"

static VEProject *project;

static NSString *Places(VETrackKind kind)
{
  NSMutableArray *parts = [NSMutableArray array];
  for (VEClip *clip in [project.timeline trackForKind: kind].clips)
    [parts addObject: [NSString stringWithFormat: @"%g-%g(%g)",
      round(clip.timelineStart * 1000.0) / 1000.0,
      round(clip.timelineEnd * 1000.0) / 1000.0,
      round(clip.sourceIn * 1000.0) / 1000.0]];
  return [parts componentsJoinedByString: @" "];
}

static VEMediaAsset *Asset(NSString *name, VEMediaType type, double seconds)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.uniqueID = name;
  asset.name = name;
  asset.fileURL =
    [NSURL fileURLWithPath: [@"/nowhere/" stringByAppendingString: name]];
  asset.mediaType = type;
  asset.durationSeconds = seconds;
  asset.hasAudio = type != VEMediaTypeImage;
  if (type != VEMediaTypeAudio)
    {
      asset.width = 1920;
      asset.height = 1080;
    }
  [project addAsset: asset];
  return asset;
}

static BOOL RoundTrip(VECommand *command, NSString *places)
{
  NSDictionary *before = [project plistRepresentation];
  if (![command isValid] || ![command execute])
    return NO;
  BOOL good = [Places(VETrackKindMain) isEqualToString: places];
  if (!good)
    NSLog(@"%@ instead of %@", Places(VETrackKindMain), places);
  NSDictionary *after = [project plistRepresentation];
  [command undo];
  good = good && [[project plistRepresentation] isEqual: before];
  [command redo];
  good = good && [[project plistRepresentation] isEqual: after];
  [command undo];
  return good && [[project plistRepresentation] isEqual: before];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  project = [VEProject new];
  VETimeline *timeline = project.timeline;
  NSString *moment = @"Screen Recording 2026-01-31 12-34-56.mkv";
  VEMediaAsset *film = Asset(moment, VEMediaTypeVideo, 20.0);
  VEMediaAsset *voice =
    Asset(@"Voice 2026-01-31 12-34-56.flac", VEMediaTypeAudio, 20.0);
  VEMediaAsset *photo = Asset(@"photo.png", VEMediaTypeImage, 0.0);
  VEClip *first = [project clipOfAsset: film];
  VEClip *last = [project clipOfAsset: photo];
  PASS(first.timelineDuration == 20.0 && last.timelineDuration
       == project.settings.defaultImageDuration, "a clip of a whole medium");
  last.sourceOut = 4.0;
  [timeline appendClipsToMain: @[ first, last ]];
  VEClip *sound = [project clipOfAsset: voice];
  [[timeline trackForKind: VETrackKindMusic] addClip: sound];
  PASS([project isStill: last] && ![project isStill: first]
       && [project hasSound: first] && ![project hasSound: last]
       && ![project hasPicture: sound] && [project hasPicture: last],
       "what a clip is");
  PASS_EQUAL([project soundsRecordedWithClip: first], @[ sound ],
             "the sound of a recording is found");

  NSError *error = nil;
  VEClip *photoClip = [project clipOfAsset: photo];
  photoClip.sourceOut = 2.0;
  PASS(RoundTrip([VEFilmEdits commandToInsertClips: @[ photoClip ]
    atTime: 5.0 inProject: project name: @"Insert" error: &error],
    @"0-5(0) 5-7(0) 7-22(5) 22-26(0)"), "the storyline is opened at a time");
  PASS(RoundTrip([VEFilmEdits commandToInsertClips: @[ photoClip ]
    atTime: 20.0 inProject: project name: @"Insert" error: &error],
    @"0-20(0) 20-22(0) 22-26(0)"), "or at a cut without cutting");
  PASS([VEFilmEdits commandToInsertClips: @[ photoClip ] atTime: 0.05
         inProject: project name: @"Insert" error: &error] == nil
       && [[error localizedDescription] length] > 0,
       "a sliver is refused with a reason");

  VEClip *still = nil;
  PASS(RoundTrip([VEFilmEdits commandToFreezeAtTime: 5.0 seconds: 3.0
    inProject: project still: &still error: &error],
    @"0-5(0) 5-8(5) 8-23(5) 23-27(0)") && still.isFrozen,
    "a picture is held");
  PASS([VEFilmEdits commandToFreezeAtTime: 99.0 seconds: 3.0
         inProject: project still: &still error: &error] == nil,
       "but not where there is none");

  PASS([VEFilmEdits longestTransition: VETransitionDissolve
         atEdge: VETransitionEdgeOut ofClip: first inProject: project] == 2.0
       && [VEFilmEdits longestTransition: VETransitionFadeToBlack
            atEdge: VETransitionEdgeOut ofClip: first inProject: project]
          == 10.0, "how long a transition can be");
  VECommand *fly = [VEFilmEdits commandToAddTransition: VETransitionFlyIn
    seconds: 1.0 borderWidth: 0.1 borderColor: @"#FF0000"
     toEdge: VETransitionEdgeIn ofClip: last inProject: project];
  PASS([fly execute] && first.transitionOut.borderWidth == 0.1
       && [first.transitionOut.borderColorHex isEqual: @"#FF0000"]
       && last.transitionIn == nil, "a transition gets its border");
  [fly undo];
  PASS(first.transitionOut == nil && RoundTrip(fly, @"0-20(0) 19-23(0)"),
       "in one step");

  PASS_EQUAL(([VEFilmEdits ranges: @[ @[ @1, @2 ], @[ @3, @3.2 ] ]
                   leavingAtStart: 0.25 atEnd: 0.25]),
             (@[ @[ @1.25, @1.75 ] ]), "room is left around a pause");
  VEShortenWaitingCommand *cut = (id)[VEFilmEdits
    commandToShortenRanges: @[ @[ @5, @7 ], @[ @10, @11 ] ] ofClip: first
    speed: 0.0 soundFade: 0.08 inProject: project error: &error];
  [cut execute];
  VEClip *middle = timeline.mainTrack.clips[1];
  VEClip *spoken = [timeline trackForKind: VETrackKindMusic].clips[1];
  PASS_EQUAL(Places(VETrackKindMain), @"0-5(0) 5-8(7) 8-17(11) 17-21(0)",
             "pauses are cut out of the picture");
  PASS_EQUAL(Places(VETrackKindMusic), @"0-5(0) 5-8(7) 8-17(11)",
             "and out of the sound");
  PASS(first.fadeInSeconds == 0.0 && first.fadeOutSeconds == 0.08
       && middle.fadeInSeconds == 0.08 && middle.fadeOutSeconds == 0.08
       && spoken.fadeInSeconds == 0.08
       && timeline.mainTrack.clips[2].fadeOutSeconds == 0.0,
       "with a short fade on both sides of a cut and nowhere else");
  [cut undo];
  PASS(RoundTrip(cut, @"0-5(0) 5-8(7) 8-17(11) 17-21(0)"), "undone and redone");

  NSArray *bad = @[ @[ @[ @0.05, @1 ] ], @[ @[ @5, @6 ], @[ @6.05, @7 ] ],
                    @[ @[ @18, @19.95 ] ], @[ @[ @19, @21 ] ],
                    @[ @[ @5, @5.05 ] ] ];
  BOOL refused = YES;
  for (NSArray *ranges in bad)
    refused = refused && [VEFilmEdits commandToShortenRanges: ranges
      ofClip: first speed: 0.0 soundFade: 0.0 inProject: project
      error: &error] == nil;
  PASS(refused, "pieces that are too short to stay are refused");
  PASS(([VEFilmEdits commandToShortenRanges: @[ @[ @0, @3 ], @[ @3, @4 ],
         @[ @18, @20 ] ] ofClip: first speed: 0.0 soundFade: 0.0
         inProject: project error: &error] != nil), "but not the ends");
  PASS(([VEFilmEdits commandToShortenRanges: @[ @[ @1, @3 ] ] ofClip: first
         speed: 21.0 soundFade: 0.0 inProject: project error: &error] == nil),
       "nor is anything played faster than possible");

  VECommand *hide = [VEFilmEdits commandToHideArea: NSMakeRect(0.5, 0, 0.5, 1)
    ofClip: first from: 4.0 to: 6.0 inProject: project error: &error];
  [hide execute];
  NSArray<VEClip *> *parts = timeline.mainTrack.clips;
  PASS([parts count] == 4 && [parts[0].effects count] == 0
       && [parts[1].effects count] == 1 && [parts[2].effects count] == 0
       && parts[1].timelineStart == 4.0 && parts[1].timelineEnd == 6.0
       && fabs([parts[1].effects[0] valueForParameterNamed: @"center-x"]
               - 0.75) < 1e-6, "an area is hidden for a part of the time");
  [hide undo];
  hide = [VEFilmEdits commandToHideArea: NSMakeRect(0.5, 0, 0.5, 1)
    ofClip: first from: 4.0 to: 6.0 inProject: project error: &error];
  PASS(RoundTrip(hide, @"0-4(0) 4-6(4) 6-20(6) 20-24(0)"),
       "undone and redone in one step");
  PASS(RoundTrip([VEFilmEdits commandToHideArea: NSMakeRect(0, 0, 0.5, 0.5)
    ofClip: first from: 0.0 to: 20.0 inProject: project error: &error],
    @"0-20(0) 20-24(0)"), "the whole clip is not cut");
  PASS([VEFilmEdits commandToHideArea: NSMakeRect(0, 0, 0.5, 0.5)
         ofClip: first from: 4.0 to: 26.0 inProject: project error: &error]
         == nil, "times outside of the clip are refused");
  /* What a later step changes is the clip that is there after a redo. */
  VEAddSoundCommand *add = [[[VEAddSoundCommand alloc]
    initWithTimeline: timeline clips: @[ [project clipOfAsset: voice] ]
    preferredTrackID: nil atTime: 21.0 name: @"Sound"] autorelease];
  [add execute];
  VESplitClipCommand *split = [[[VESplitClipCommand alloc]
    initWithTimeline: timeline
              clipID: [timeline trackForKind: VETrackKindMusic]
                        .clips[1].uniqueID atTime: 30.0] autorelease];
  [split execute];
  NSString *places = Places(VETrackKindMusic);
  [split undo];
  [add undo];
  [add redo];
  [split redo];
  PASS_EQUAL(Places(VETrackKindMusic), places,
             "a sound that is added again can be split again");
  [arp release];
  return 0;
}
