/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The viewer's spectrum shows what is actually heard: the engine reads
 * the sound of the frame and reports it as bands. A tone has to show up
 * where it sits, silence has to show up as nothing. */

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

static VEProject *projectWithSound(BOOL withTone)
{
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 320;
  settings.height = 180;

  VEProject *project = [VEProject new];
  project.settings = settings;

  VEMediaAsset *asset = [VEMediaAsset new];
  asset.fileURL = [NSURL fileURLWithPath:
    withTone ? VETestWAV() : VETestRedMP4()];
  asset.hasAudio = YES;
  [project addAsset: asset];
  [asset release];

  VEClip *clip = [VEClip clipWithAssetID:
                    [[project.assets firstObject] uniqueID]];
  clip.sourceIn = 0.0;
  clip.sourceOut = 2.0;
  if (withTone)
    [[project.timeline trackForKind: VETrackKindMusic] addClip: clip];
  else
    [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];
  return [project autorelease];
}

static NSArray<NSNumber *> *bandsOf(VEProject *project, double time)
{
  VEMLTEngine *engine = [VEMLTEngine new];
  NSError *error = nil;
  if (![engine synchronizeWithProject: project error: &error])
    {
      [engine release];
      return nil;
    }
  NSArray<NSNumber *> *bands =
    [[engine audioFrequencyBandsAtTime: time] retain];
  [engine release];
  return [bands autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  NSArray<NSNumber *> *tone = bandsOf(projectWithSound(YES), 1.0);
  PASS([tone count] == 16, "the sound is reported as sixteen bands (%lu)",
       (unsigned long)[tone count]);

  double loudest = 0.0;
  NSUInteger loudestBand = 0;
  double total = 0.0;
  for (NSUInteger i = 0; i < [tone count]; i++)
    {
      double value = [tone[i] doubleValue];
      total += value;
      if (value > loudest)
        {
          loudest = value;
          loudestBand = i;
        }
    }
  PASS(total > 0.0, "a tone is heard (%.3f)", total);
  PASS(loudestBand < [tone count] / 2,
       "and the band it fills is at the low end, where the tone sits "
       "(band %lu of %lu)", (unsigned long)loudestBand,
       (unsigned long)[tone count]);

  NSArray<NSNumber *> *silence = bandsOf(projectWithSound(NO), 1.0);
  double quiet = 0.0;
  for (NSNumber *band in silence)
    quiet += [band doubleValue];
  PASS(quiet < total / 4.0,
       "silence shows up as next to nothing (%.3f against %.3f)",
       quiet, total);

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
