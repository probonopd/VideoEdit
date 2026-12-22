/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Speed and reverse playback (SPEC 18) on the rendered picture: the
 * fixture brightens from black to white as it runs, so a frame tells
 * where in the source it came from. Half speed reaches the same picture
 * half as fast, a reversed clip starts where the source ends, and a
 * freeze frame shows one picture all along. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VESpeedKeyframe.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VETimeline.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

/* The whole four second ramp as one clip, at the given speed and
 * direction. */
static VEProject *rampProject(double speed, BOOL reversed)
{
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 160;
  settings.height = 120;

  VEProject *project = [VEProject new];
  project.settings = settings;

  VEMediaAsset *asset = [VEMediaAsset new];
  asset.fileURL = [NSURL fileURLWithPath: VETestRampMP4()];
  asset.durationSeconds = 4.0;
  [project addAsset: asset];
  [asset release];

  VEClip *clip = [VEClip clipWithAssetID: project.assets.firstObject.uniqueID];
  clip.sourceIn = 0.0;
  clip.sourceOut = 4.0;
  clip.speed = speed;
  clip.reversed = reversed;
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];
  return [project autorelease];
}

/* The picture at source second three, held for four seconds. */
static VEProject *frozenProject(void)
{
  VEProject *project = rampProject(1.0, NO);
  VEClip *clip = project.timeline.mainTrack.clips.firstObject;
  clip.frozen = YES;
  clip.sourceIn = 3.0;
  clip.sourceOut = 7.0;
  return project;
}

static double luminanceAt(VEProject *project, double time)
{
  VEMLTEngine *engine = [VEMLTEngine new];
  NSError *error = nil;
  if (![engine synchronizeWithProject: project error: &error])
    {
      [engine release];
      return -1.0;
    }
  [engine setPreviewSize: NSMakeSize(160, 120)];
  NSImage *frame = [engine renderFrameAtTime: time];
  double luma = frame ? VETestMeanLuminance(frame) : -1.0;
  [engine release];
  return luma;
}

/* Four seconds with a 440 Hz tone, or the part of them that is given. */
static VEProject *toneProject(double speed, BOOL reversed, BOOL keepsPitch,
                              double from, double to)
{
  VEProject *project = rampProject(speed, reversed);
  VEMediaAsset *asset = project.assets.firstObject;
  asset.fileURL = [NSURL fileURLWithPath: VETestToneMP4()];
  asset.hasAudio = YES;
  VEClip *clip = project.timeline.mainTrack.clips.firstObject;
  clip.sourceIn = from;
  clip.sourceOut = to;
  clip.keepsPitch = keepsPitch;
  return project;
}

/* The pitch in the preview, away from both ends, where the pitch
 * shifter is still filling its buffer. */
static double previewPitch(VEProject *project, double *seconds)
{
  VEMLTEngine *engine = [VEMLTEngine new];
  double pitch = -1.0;
  *seconds = 0.0;
  if ([engine synchronizeWithProject: project error: NULL])
    {
      *seconds = [engine duration];
      VETestSound sound =
        VETestEngineSound(engine, 0.0, MIN(*seconds, 2.0), 0);
      VETestSound part = VETestPartOfSound(sound, 0.8, 0.6);
      pitch = VETestLevel(part) > 0.01 ? VETestPitch(part) : 0.0;
      VETestFreeSound(part);
      VETestFreeSound(sound);
    }
  [engine release];
  return pitch;
}

static void checkPitch(double speed, BOOL reversed)
{
  const char *way = reversed ? "backwards" : "forwards";
  double seconds = 0.0;
  double kept =
    previewPitch(toneProject(speed, reversed, YES, 0.0, 4.0), &seconds);
  PASS(fabs(kept - 440.0) < 12.0,
       "%s at %gx the tone keeps its pitch (%.0f Hz)", way, speed, kept);
  PASS(fabs(seconds - 4.0 / speed) < 0.05,
       "and four seconds last %.1f (%.2f)", 4.0 / speed, seconds);
  double shifted =
    previewPitch(toneProject(speed, reversed, NO, 0.0, 4.0), &seconds);
  PASS(fabs(shifted - 440.0 * speed) < 12.0 * speed,
       "without, it changes with the speed (%.0f Hz)", shifted);
  PASS(fabs(seconds - 4.0 / speed) < 0.05, "for as long (%.2f)", seconds);
}

static void checkExportedPitch(BOOL keepsPitch, double expected)
{
  NSError *error = nil;
  NSString *path =
    VETestExport(toneProject(2.0, NO, keepsPitch, 0.0, 4.0), @"pitch.mp4",
                 nil, &error);
  PASS(path != nil, "the clip at 2x is exported (%s)",
       error ? error.localizedDescription.UTF8String : "-");
  if (path == nil)
    return;
  VETestSound sound = VETestFileSound(path);
  VETestSound part = VETestPartOfSound(sound, 0.8, 0.6);
  double pitch = VETestPitch(part);
  PASS(fabs(pitch - expected) < 15.0,
       "%s its pitch in the file (%.0f Hz)",
       keepsPitch ? "keeping" : "not keeping", pitch);
  PASS(fabs(sound.count / 48000.0 - 2.0) < 0.12,
       "which lasts half as long (%.2f s)", sound.count / 48000.0);
  VETestFreeSound(part);
  VETestFreeSound(sound);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  checkPitch(2.0, NO);
  checkPitch(0.5, NO);
  checkPitch(2.0, YES);
  checkPitch(0.5, YES);
  checkExportedPitch(YES, 440.0);
  checkExportedPitch(NO, 880.0);

  VEProject *forward = rampProject(1.0, NO);
  double early = luminanceAt(forward, 0.5);
  double late = luminanceAt(forward, 3.5);
  PASS(early >= 0.0 && late >= 0.0, "the ramp renders (%.1f, %.1f)",
       early, late);
  PASS(late > early + 40.0,
       "and gets brighter as it runs (%.1f to %.1f)", early, late);

  /* Backwards: the film starts where the source ends. */
  VEProject *backwards = rampProject(1.0, YES);
  double reversedEarly = luminanceAt(backwards, 0.5);
  double reversedLate = luminanceAt(backwards, 3.5);
  PASS(reversedEarly > late - 25.0,
       "a reversed clip starts at the end of the source (%.1f against %.1f)",
       reversedEarly, late);
  PASS(reversedLate < reversedEarly - 40.0,
       "and gets darker as it runs (%.1f to %.1f)",
       reversedEarly, reversedLate);

  /* Half speed: the picture of source second two arrives at second four
   * of the film. */
  VEProject *slow = rampProject(0.5, NO);
  double slowLate = luminanceAt(slow, 3.9);
  PASS(fabs(slowLate - luminanceAt(forward, 1.95)) < 25.0,
       "half speed reaches the same picture half as fast (%.1f against %.1f)",
       slowLate, luminanceAt(forward, 1.95));

  /* A clip that starts in the middle of its source shows and keeps that
   * place at any speed: both of these start at source second two. */
  for (NSNumber *speed in @[ @2.0, @0.5 ])
    {
      VEProject *part = rampProject([speed doubleValue], NO);
      VEClip *clip = part.timeline.mainTrack.clips.firstObject;
      clip.sourceIn = 2.0;
      double start = luminanceAt(part, 0.0);
      double wanted = luminanceAt(forward, 2.0);
      PASS(fabs(start - wanted) < 8.0,
           "a trimmed clip at %gx starts where it was trimmed "
           "(%.1f against %.1f)", [speed doubleValue], start, wanted);
      clip.reversed = YES;
      clip.sourceOut = 3.0;
      start = luminanceAt(part, 0.0);
      wanted = luminanceAt(forward, 3.0);
      PASS(fabs(start - wanted) < 8.0,
           "and backwards where it ends (%.1f against %.1f)", start, wanted);
    }

  /* A project from when speed could be keyed: nothing can render a ramp,
   * so the clip plays at the one speed it has, which is also the one its
   * length on the timeline comes from. */
  {
    VEProject *keyed = rampProject(2.0, NO);
    VEClip *clip = keyed.timeline.mainTrack.clips.firstObject;
    VESpeedKeyframe *key = [[VESpeedKeyframe new] autorelease];
    key.time = 0.5;
    key.speed = 4.0;
    [clip.speedKeyframes addObject: key];
    double shown = luminanceAt(keyed, 1.5);
    double wanted = luminanceAt(forward, 3.0);
    PASS(fabs(shown - wanted) < 8.0,
         "a clip with keyed speed plays at its own speed (%.1f against %.1f)",
         shown, wanted);
  }

  /* The speed of a clip that is already on screen. */
  {
    VEProject *project = rampProject(1.0, NO);
    VEClip *clip = project.timeline.mainTrack.clips.firstObject;
    VEMLTEngine *engine = [VEMLTEngine new];
    [engine synchronizeWithProject: project error: NULL];
    [engine setPreviewSize: NSMakeSize(160, 120)];
    [engine renderFrameAtTime: 1.0];
    clip.speed = 2.0;
    [engine projectDidChange];
    PASS(fabs([engine duration] - 2.0) < 0.05,
         "a clip set to 2x lasts half as long at once (%.2f)",
         [engine duration]);
    double fast = VETestMeanLuminance([engine renderFrameAtTime: 1.0]);
    double wanted = luminanceAt(forward, 2.0);
    PASS(fabs(fast - wanted) < 8.0,
         "and shows its middle after one second (%.1f against %.1f)",
         fast, wanted);
    [engine release];
  }

  VEProject *frozen = frozenProject();
  double frozenEarly = luminanceAt(frozen, 0.5);
  double frozenLate = luminanceAt(frozen, 3.5);
  double sourceThree = luminanceAt(forward, 3.0);
  PASS(fabs(frozenEarly - sourceThree) < 10.0,
       "a freeze frame shows the picture it holds (%.1f against %.1f)",
       frozenEarly, sourceThree);
  PASS(fabs(frozenLate - frozenEarly) < 3.0,
       "all along, beyond the end of the source (%.1f, %.1f)",
       frozenEarly, frozenLate);

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
