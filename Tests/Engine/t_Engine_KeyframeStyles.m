/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* How a keyed value travels reaches the picture: an opacity ramp that
 * eases in is still dark a quarter of the way through where a straight
 * one is already brighter, and a held one has not moved at all. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEKeyframes.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VETimeline.h"
#import "VETestFixtures.h"

static double brightnessWithStyle(VEKeyframeStyle style)
{
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 320;
  settings.height = 180;

  VEProject *project = [VEProject new];
  project.settings = settings;
  VEMediaAsset *asset = [VEMediaAsset new];
  asset.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  [project addAsset: asset];
  [asset release];

  VEClip *clip = [VEClip clipWithAssetID:
                    [[project.assets firstObject] uniqueID]];
  clip.sourceIn = 0.0;
  clip.sourceOut = 2.0;
  [clip.opacityKeyframes setValue: 0.0 atTime: 0.0];
  [clip.opacityKeyframes setValue: 1.0 atTime: 2.0];
  [clip.opacityKeyframes setStyleForAllKeys: style];
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];

  VEMLTEngine *engine = [VEMLTEngine new];
  NSError *error = nil;
  double luma = -1.0;
  if ([engine synchronizeWithProject: project error: &error])
    {
      [engine setPreviewSize: NSMakeSize(320, 180)];
      NSImage *frame = [engine renderFrameAtTime: 0.5];
      if (frame != nil)
        luma = VETestMeanLuminance(frame);
    }
  [engine release];
  [project release];
  return luma;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  double straight = brightnessWithStyle(VEKeyframeStyleLinear);
  double eased = brightnessWithStyle(VEKeyframeStyleSmooth);
  double held = brightnessWithStyle(VEKeyframeStyleHold);

  PASS(straight > 0.0, "a clip fading in is partly there a quarter of "
       "the way through (%.1f)", straight);
  PASS(eased < straight - 1.0,
       "easing in it is still darker at that point (%.1f against %.1f)",
       eased, straight);
  PASS(held < eased,
       "and holding its first value it has not come up at all "
       "(%.1f against %.1f)", held, eased);

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
