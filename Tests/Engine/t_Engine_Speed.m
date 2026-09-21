/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Speed and reverse playback (SPEC 18) on the rendered picture: the
 * fixture brightens from black to white as it runs, so a frame tells
 * where in the source it came from. Half speed reaches the same picture
 * half as fast, and a reversed clip starts where the source ends. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VETimeline.h"
#import "VETestFixtures.h"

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

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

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

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
