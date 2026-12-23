/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A new speed takes the voice that was recorded with a clip along. */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VESpeedCommand.h"
#import "VETimeline.h"
#import "VETrack.h"

static VEProject *project = nil;
static VECommandStack *stack = nil;

static VEClip *Clip(NSString *name, NSString *file, VEMediaType type,
                    double from, double to, double start)
{
  VEMediaAsset *asset = [project assetWithID: file];
  if (asset == nil)
    {
      asset = [[VEMediaAsset new] autorelease];
      asset.uniqueID = file;
      asset.fileURL = [NSURL fileURLWithPath:
        [@"/films" stringByAppendingPathComponent: file]];
      asset.mediaType = type;
      asset.hasAudio = YES;
      asset.durationSeconds = 100.0;
      [project addAsset: asset];
    }
  VEClip *clip = [[VEClip clipWithAssetID: file] autorelease];
  clip.uniqueID = name;
  clip.sourceIn = from;
  clip.sourceOut = to;
  clip.timelineStart = start;
  return clip;
}

/* A recording in two clips, 0-10 and 10-20, another film behind it, the voice
 * of the recording in one piece and music under the other film. */
static void MakeFilm(void)
{
  [project release];
  [stack release];
  project = [VEProject new];
  stack = [VECommandStack new];
  NSString *film = @"Screen Recording 2026-01-31 12-34-56.mkv";
  [project.timeline appendClipsToMain: @[
    Clip(@"one", film, VEMediaTypeVideo, 0, 10, 0),
    Clip(@"two", film, VEMediaTypeVideo, 10, 20, 0),
    Clip(@"dog", @"dog.mp4", VEMediaTypeVideo, 0, 10, 0) ]];
  VETrack *sound = [project.timeline trackForKind: VETrackKindMusic];
  [sound addClip: Clip(@"voice", @"Voice 2026-01-31 12-34-56.flac",
                       VEMediaTypeAudio, 0, 20, 0)];
  [sound addClip: Clip(@"song", @"song.mp3", VEMediaTypeAudio, 0, 8, 21)];
}

static VEClip *Find(NSString *name)
{
  return [project.timeline clipWithID: name];
}

static NSString *Film(void)
{
  NSMutableArray *tracks = [NSMutableArray array];
  for (VETrack *track in @[ project.timeline.mainTrack,
         [project.timeline trackForKind: VETrackKindMusic] ])
    {
      NSMutableArray *clips = [NSMutableArray array];
      for (VEClip *clip in track.clips)
        [clips addObject: [NSString stringWithFormat: @"%g-%g(%g)",
          clip.timelineStart, clip.timelineEnd, clip.speed]];
      [tracks addObject: [clips componentsJoinedByString: @" "]];
    }
  return [tracks componentsJoinedByString: @" | "];
}

static NSString * const whole =
  @"0-10(1) 10-20(1) 20-30(1) | 0-20(1) 21-29(1)";

static BOOL Play(NSArray<NSString *> *names, double speed, NSString *key)
{
  NSMutableArray *clips = [NSMutableArray array];
  for (NSString *name in names)
    [clips addObject: Find(name)];
  VESpeedCommand *command = [[[VESpeedCommand alloc] initWithProject: project
    clips: clips speed: speed keepsPitch: nil] autorelease];
  command.coalescingKey = key;
  return [stack executeCommand: command];
}

static void Undone(const char *what)
{
  NSString *film = Film();
  [stack undo];
  PASS([Film() isEqual: whole] && ![stack canUndo], "%s: one undo", what);
  [stack redo];
  PASS_EQUAL(Film(), film, "%s: redone", what);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  MakeFilm();
  PASS(Play(@[ @"one", @"two" ], 2.0, nil), "both parts of a recording");
  PASS_EQUAL(Film(),
    @"0-5(2) 5-10(2) 10-20(1) | 0-5(2) 5-10(2) 11-19(1)",
    "the voice plays along, and the music follows the picture");
  Undone("both");
  PASS(Play(@[ @"one", @"two" ], 1.0, nil), "and as recorded");
  PASS_EQUAL(Film(),
    @"0-10(1) 10-20(1) 20-30(1) | 0-10(1) 10-20(1) 21-29(1)",
    "the voice goes back, too");

  MakeFilm();
  PASS(Play(@[ @"one" ], 2.0, nil), "one part");
  PASS_EQUAL(Film(), @"0-5(2) 5-15(1) 15-25(1) | 0-5(2) 5-15(1) 16-24(1)",
             "a voice that is longer is cut where the clip ends");
  Undone("one part");
  MakeFilm();
  PASS(Play(@[ @"two" ], 0.5, nil), "the other part");
  PASS_EQUAL(Film(), @"0-10(1) 10-30(0.5) 30-40(1) | "
             @"0-10(1) 10-30(0.5) 31-39(1)", "or where it begins");

  MakeFilm();
  PASS(Play(@[ @"one", @"voice" ], 2.0, nil), "the voice chosen as well");
  PASS_EQUAL(Film(), @"0-5(2) 5-15(1) 15-25(1) | 0-5(2) 5-15(1) 16-24(1)",
             "gives the same");
  MakeFilm();
  PASS(Play(@[ @"song" ], 2.0, nil), "music alone");
  PASS_EQUAL(Film(), @"0-10(1) 10-20(1) 20-30(1) | 0-20(1) 21-25(2)",
             "moves nothing else");
  MakeFilm();
  PASS(Play(@[ @"dog" ], 2.0, nil), "another film");
  PASS_EQUAL(Film(), @"0-10(1) 10-20(1) 20-25(2) | 0-20(1) 20.5-28.5(1)",
             "has no voice to take along");

  MakeFilm();
  PASS(Play(@[ @"one" ], 2.0, @"speed") && Play(@[ @"one" ], 8.0, @"speed")
       && Play(@[ @"one" ], 0.5, @"speed")
       && Play(@[ @"one" ], 2.0, @"speed"), "a slider");
  PASS_EQUAL(Film(), @"0-5(2) 5-15(1) 15-25(1) | 0-5(2) 5-15(1) 16-24(1)",
             "ends where its last value alone would have");
  Undone("a slider");

  MakeFilm();
  Find(@"one").muted = YES;
  Find(@"voice").reversed = YES;
  PASS(Play(@[ @"one" ], 2.0, nil), "a voice that plays backwards");
  PASS(Find(@"voice").speed == 1.0, "does not belong to the picture any more");
  PASS_EXCEPTION(Play(@[ @"one" ], 0.0, nil), NSInvalidArgumentException,
                 "a speed of nothing");
  [arp release];
  return 0;
}
