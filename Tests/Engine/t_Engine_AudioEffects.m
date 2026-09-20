/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The audio effects a clip carries have to reach the MLT graph, or they
 * are heard neither in the preview nor in the export (SPEC 19). Checked
 * on the serialized graph, where each effect shows up as its filter. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEAudioEffect.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VETimeline.h"
#import "VETestFixtures.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 640;
  settings.height = 360;

  VEProject *project = [VEProject new];
  project.settings = settings;

  VEMediaAsset *asset = [VEMediaAsset new];
  asset.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  [project addAsset: asset];

  VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
  clip.sourceIn = 0.0;
  clip.sourceOut = 2.0;
  VEAudioEffect *normalize =
    [VEAudioEffect audioEffectWithType: VEAudioEffectTypeNormalize
                                params: @{ @"target": @(-18.0) }];
  [clip.audioEffects addObject: normalize];
  [normalize release];
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];

  VEMLTEngine *engine = [VEMLTEngine new];
  NSError *error = nil;
  PASS([engine synchronizeWithProject: project error: &error] == YES,
       "a project with a normalized clip builds (%s)",
       error ? error.localizedDescription.UTF8String : "-");

  NSString *xml = engine.mltXMLString;
  PASS([xml rangeOfString: @"dynamic_loudness"].location != NSNotFound,
       "the loudness filter is in the graph");
  PASS([xml rangeOfString: @"-18"].location != NSNotFound,
       "with the target loudness that was asked for");

  PASS([engine renderFrameAtTime: 0.5] != nil,
       "and the preview still renders");

  [engine release];
  [project release];
  [asset release];
  VETestCleanupFixtures();
  [arp release];
  return 0;
}
