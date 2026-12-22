/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Splitting a clip changes nothing that is seen or heard: the film shows
 * the same frames before, at and after the cut, whichever way the clip
 * plays and whatever moves in it.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

#import "Testing.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEAutoMotionPreset.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEKeyframes.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

enum { W = 320, H = 180 };

static void check(const char *what, double from, double to,
                  const double *cuts, int count, void (^change)(VEClip *))
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = 320;
  project.settings.height = 180;
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: VETestToneMP4()];
  asset.durationSeconds = 4.0;
  asset.hasAudio = YES;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = from;
  clip.sourceOut = to;
  change(clip);
  [project.timeline appendClipsToMain: @[ clip ]];

  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  double length = [engine duration];
  int frames = (int)lround(length * 25.0);
  NSMutableArray<NSData *> *whole = [NSMutableArray array];
  for (int i = 0; i < frames; i++)
    [whole addObject: VETestEnginePicture(engine, (i + 0.1) / 25.0, W, H)];
  VETestSound before = VETestEngineSound(engine, 0.0, length, 0);

  NSString *part = clip.uniqueID;
  for (int i = 0; i < count; i++)
    part = [project.timeline splitClipWithID: part atTime: cuts[i]];
  [engine projectDidChange];
  PASS(part != nil && fabs([engine duration] - length) < 0.001,
       "%s: split, the film is as long as it was", what);
  double worst = 0.0;
  int where = -1;
  for (int i = 0; i < frames; i++)
    {
      double difference = VETestPictureDifference(whole[i],
        VETestEnginePicture(engine, (i + 0.1) / 25.0, W, H));
      if (difference > worst)
        {
          worst = difference;
          where = i;
        }
    }
  PASS(worst < 0.6, "%s: and every frame is the same (%.2f at frame %d)",
       what, worst, where);

  VETestSound after = VETestEngineSound(engine, 0.0, length, 0);
  double loudest = 0.0;
  for (int i = 0; i + 1 < frames / 5; i++)
    {
      VETestSound a = VETestPartOfSound(before, i / 5.0, 0.2);
      VETestSound b = VETestPartOfSound(after, i / 5.0, 0.2);
      loudest = MAX(loudest, fabs(VETestLevel(a) - VETestLevel(b)));
      VETestFreeSound(a);
      VETestFreeSound(b);
    }
  PASS(loudest < 0.012, "%s: and as loud (%.3f)", what, loudest);
  VETestFreeSound(before);
  VETestFreeSound(after);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  const double one[] = { 0.92 }, two[] = { 0.6, 1.24 };

  check("a plain clip", 0.4, 2.4, two, 2, ^(VEClip *clip) { });
  check("a reversed clip", 0.4, 2.4, two, 2,
        ^(VEClip *clip) { clip.reversed = YES; });
  /* Without keeping the pitch: what keeps it starts anew at the cut and
   * needs a moment for that. */
  check("a fast clip", 0.4, 3.6, one, 1, ^(VEClip *clip) {
    clip.speed = 2.0;
    clip.keepsPitch = NO;
  });
  check("a fast reversed clip", 0.4, 3.6, one, 1, ^(VEClip *clip) {
    clip.speed = 2.0;
    clip.keepsPitch = NO;
    clip.reversed = YES;
  });
  check("a slow reversed clip", 1.0, 2.0, two, 2, ^(VEClip *clip) {
    clip.speed = 0.5;
    clip.keepsPitch = NO;
    clip.reversed = YES;
  });
  check("a clip to the end of its file, reversed", 2.0, 4.0, one, 1,
        ^(VEClip *clip) { clip.reversed = YES; });
  check("a frozen clip", 0.4, 2.4, one, 1,
        ^(VEClip *clip) { clip.frozen = YES; });
  void (^keys)(VEClip *) = ^(VEClip *clip) {
    [clip.positionXKeyframes setValue: 0.0 atTime: 0.0];
    [clip.positionXKeyframes setValue: 200.0 atTime: 1.8];
    [clip.scaleKeyframes setValue: 1.0 atTime: 0.4];
    [clip.scaleKeyframes setValue: 0.5 atTime: 1.6];
    [clip.rotationKeyframes setValue: 0.0 atTime: 0.0];
    [clip.rotationKeyframes setValue: 90.0 atTime: 2.0];
    [clip.opacityKeyframes setValue: 0.2 atTime: 0.0];
    [clip.opacityKeyframes setValue: 1.0 atTime: 1.0];
    [clip.volumeKeyframes setValue: 1.0 atTime: 0.0];
    [clip.volumeKeyframes setValue: 0.2 atTime: 2.0];
  };
  check("a clip with keys", 0.4, 2.4, two, 2, keys);
  check("a reversed clip with keys", 0.4, 2.4, two, 2, ^(VEClip *clip) {
    clip.reversed = YES;
    keys(clip);
  });
  check("held keys", 0.4, 2.4, two, 2, ^(VEClip *clip) {
    keys(clip);
    [clip.positionXKeyframes setStyleForAllKeys: VEKeyframeStyleHold];
  });
  check("eased keys", 0.4, 2.4, two, 2, ^(VEClip *clip) {
    keys(clip);
    for (VEKeyframes *track in [clip allKeyframeTracks])
      [track setStyleForAllKeys: VEKeyframeStyleSmooth];
  });
  for (NSInteger preset = VEAutoMotionPresetSlowZoomIn;
       preset <= VEAutoMotionPresetPanAndZoom; preset++)
    check([VEAutoMotionPresetGetTitle(preset) UTF8String], 0.4, 2.4, two, 2,
          ^(VEClip *clip) { clip.autoMotionPreset = preset; });
  check("a frozen clip that moves", 0.4, 2.4, two, 2, ^(VEClip *clip) {
    clip.frozen = YES;
    clip.autoMotionPreset = VEAutoMotionPresetPanAndZoom;
  });

  /* Titles, with the first cut while the text is still on its way. */
  NSMutableDictionary *title = [NSMutableDictionary dictionary];
  title[VETitleTextKey] = @"Title";
  title[VETitleFontSizeKey] = @40;
  title[VETitleBackgroundColorHexKey] = @"#203060";
  void (^asTitle)(VEClip *) = ^(VEClip *clip) {
    clip.assetID = nil;
    clip.titlePayload = title;
    clip.sourceIn = 0.0;
    clip.sourceOut = 2.0;
  };
  title[VETitleFadeInSecondsKey] = @0.4;
  title[VETitleFadeOutSecondsKey] = @0.4;
  check("a title that fades", 0.0, 2.0, two, 2, asTitle);
  title[VETitleAnimationDurationKey] = @1.0;
  check("a title that rises", 0.0, 2.0, two, 2, asTitle);
  title[VETitleTextKey] = @"One\nTwo\nThree\nFour\nFive\nSix\nSeven";
  check("credits that roll", 0.0, 2.0, two, 2, asTitle);
  check("fades", 0.4, 2.4, one, 1, ^(VEClip *clip) {
    clip.fadeInSeconds = 0.6;
    clip.fadeOutSeconds = 0.6;
    clip.opacityFadeInDuration = 0.6;
    clip.opacityFadeOutDuration = 0.6;
  });
  check("a turned, flipped clip", 0.4, 2.4, one, 1, ^(VEClip *clip) {
    clip.flipHorizontal = YES;
    clip.rotationDegrees = 90.0;
  });

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
