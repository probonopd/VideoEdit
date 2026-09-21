/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A whole track can be turned up or down and put between the speakers,
 * on top of what each clip says for itself (SPEC 19). Measured on the
 * sound the engine reports, not on the graph. */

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
#import "../../Model/VETrack.h"
#import "VETestFixtures.h"

/* A film whose music track carries a tone, at the given gain. */
static VEProject *projectWithGain(double gain)
{
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 320;
  settings.height = 180;

  VEProject *project = [VEProject new];
  project.settings = settings;

  VEMediaAsset *tone = [VEMediaAsset new];
  tone.fileURL = [NSURL fileURLWithPath: VETestWAV()];
  tone.hasAudio = YES;
  [project addAsset: tone];
  [tone release];

  VEClip *clip = [VEClip clipWithAssetID:
                    [[project.assets firstObject] uniqueID]];
  clip.sourceIn = 0.0;
  clip.sourceOut = 2.0;
  VETrack *music = [project.timeline trackForKind: VETrackKindMusic];
  [music addClip: clip];
  [clip release];
  music.gain = gain;

  return [project autorelease];
}

/* How loud the sound is at a moment, as the sum of the frequency bands
 * the engine reports. */
static double loudnessAt(VEProject *project, double time)
{
  VEMLTEngine *engine = [VEMLTEngine new];
  NSError *error = nil;
  if (![engine synchronizeWithProject: project error: &error])
    {
      [engine release];
      return -1.0;
    }
  double total = 0.0;
  for (NSNumber *band in [engine audioFrequencyBandsAtTime: time])
    total += [band doubleValue];
  [engine release];
  return total;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  double plain = loudnessAt(projectWithGain(1.0), 1.0);
  PASS(plain > 0.0, "the tone on the music track is heard (%.3f)", plain);

  double quiet = loudnessAt(projectWithGain(0.1), 1.0);
  PASS(quiet >= 0.0 && quiet < plain,
       "turning the track down makes it quieter (%.3f against %.3f)",
       quiet, plain);

  double loud = loudnessAt(projectWithGain(2.0), 1.0);
  PASS(loud > plain,
       "and turning it up makes it louder (%.3f against %.3f)",
       loud, plain);

  /* Panning hard to one side still leaves a film that renders. */
  VEProject *panned = projectWithGain(1.0);
  [[panned.timeline trackForKind: VETrackKindMusic] setPan: -1.0];
  PASS(loudnessAt(panned, 1.0) >= 0.0,
       "a track panned to one side still plays");

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
