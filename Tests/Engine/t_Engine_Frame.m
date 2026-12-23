/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Pictures of another shape than the film: fitted into the frame, covering
 * it, turned, travelled over, and in a film that gets another frame. */

#import <AppKit/AppKit.h>
#include <math.h>
#import "Testing.h"
#import "../../Commands/VESetFormatCommand.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEAutoMotionPreset.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEEffect.h"
#import "../../Model/VEKeyframes.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

static VEProject *project;

static VEClip *film(int width, int height, NSString *path, int across,
                    int down)
{
  project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = width;
  project.settings.height = height;
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.durationSeconds = 4.0;
  asset.width = across;
  asset.height = down;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = 2.0;
  [project.timeline appendClipsToMain: @[ clip ]];
  return clip;
}

static NSData *pictureAt(double time)
{
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  NSError *error = nil;
  if (![engine synchronizeWithProject: project error: &error])
    fprintf(stderr, "not built: %s\n", error.localizedDescription.UTF8String);
  return VETestEnginePicture(engine, time, project.settings.width / 2,
                             project.settings.height / 2);
}

/* The part of the frame that is not black. */
static double lit(double time)
{
  NSData *picture = pictureAt(time);
  const unsigned char *p = [picture bytes];
  NSUInteger bright = 0, pixels = [picture length] / 3;
  for (NSUInteger i = 0; i < pixels; i++)
    if (p[3 * i] + p[3 * i + 1] + p[3 * i + 2] > 150)
      bright++;
  return pixels > 0 ? (double)bright / pixels : -1.0;
}

static void checkShape(const char *what, int width, int height, int across,
                       int down)
{
  VEClip *clip =
    film(width, height, VETestShapeMP4(across, down), across, down);
  double shape = ((double)across / down) / ((double)width / height);
  double part = MIN(shape, 1.0 / shape);
  PASS(fabs(lit(1.0) - part) < 0.03, "%s fitted leaves its sides free "
       "(%.2f of the frame)", what, lit(1.0));
  clip.fillsFrame = YES;
  PASS(lit(1.0) > 0.999, "%s fills the frame (%.3f)", what, lit(1.0));
  clip.flipHorizontal = YES;
  PASS(lit(1.0) > 0.999, "flipped, too (%.3f)", lit(1.0));
  clip.flipHorizontal = NO;
  for (NSNumber *degrees in @[ @90.0, @180.0, @30.0 ])
    {
      clip.rotationDegrees = [degrees doubleValue];
      PASS(lit(1.0) > 0.999, "and turned by %g degrees (%.3f)",
           [degrees doubleValue], lit(1.0));
    }
  clip.rotationDegrees = 0.0;
  VEEffect *contrast = [VEEffect effectWithID: @"contrast"
                                       params: @{ @"level": @1.2 }];
  [clip.effects addObject: contrast];
  PASS(lit(1.0) > 0.999, "with an effect (%.3f)", lit(1.0));
  [clip.effects removeAllObjects];
  clip.fillsFrame = NO;

  for (int preset = VEAutoMotionPresetSlowZoomIn;
       preset <= VEAutoMotionPresetPanAndZoom; preset++)
    {
      clip.autoMotionPreset = preset;
      double least = MIN(lit(0.0), MIN(lit(1.0), lit(1.96)));
      PASS(least > 0.999, "%s over %s shows no edge (%.3f)",
           VEAutoMotionPresetGetTitle(preset).UTF8String, what, least);
    }
}

/* The colours of the four corners of what is in the middle of the frame. */
static NSString *around(double inset, double time)
{
  NSData *picture = pictureAt(time);
  int w = project.settings.width / 2, h = project.settings.height / 2;
  NSMutableString *found = [NSMutableString string];
  for (int i = 0; i < 4; i++)
    {
      const unsigned char *p = (const unsigned char *)[picture bytes]
        + ((int)((i / 2 ? 1.0 - inset : inset) * h) * w
           + (int)((i % 2 ? 1.0 - inset : inset) * w)) * 3;
      [found appendString: p[0] > 110 && p[1] > 110 ? @"Y" : p[0] > 110 ? @"R"
        : p[1] > 110 ? @"G" : p[2] > 110 ? @"B" : @"."];
    }
  return found;
}

static void setFrame(int width, int height, double fps)
{
  [[[[VESetFormatCommand alloc] initWithProject: project
     frameSize: NSMakeSize(width, height) fps: fps name: @"Format"]
      autorelease] execute];
}

static void checkNewFrame(void)
{
  VEClip *clip = film(320, 180, VETestCornersMP4(), 320, 180);
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  [engine setPreviewSize: NSMakeSize(320.0, 320.0)];
  NSSize wide = [[engine renderFrameAtTime: 1.0] size];
  setFrame(180, 320, 50.0);
  PASS([engine synchronizeWithProject: project error: NULL],
       "an engine that already shows the film takes the new frame");
  NSSize upright = [[engine renderFrameAtTime: 1.0] size];
  PASS(wide.width > wide.height && upright.height > upright.width,
       "and its pictures stand upright (%gx%g)", upright.width,
       upright.height);
  PASS(fabs([engine duration] - 2.0) < 0.001 && [engine frameRate] == 50.0,
       "it lasts as long at the new rate (%g)", [engine duration]);

  PASS_EQUAL(around(0.1, 1.0), @"....", "the wide picture is fitted into it");
  clip.fillsFrame = YES;
  PASS_EQUAL(around(0.1, 1.0), @"RGBY", "or fills it");
  /* The picture is 569 pixels wide now, 194 on each side are cut off. */
  [clip.positionXKeyframes setValue: 194.0 atTime: 0.0];
  PASS_EQUAL(around(0.1, 1.0), @"RRBB", "and moved, shows its left side");
  setFrame(320, 180, 0.0);
  [clip.positionXKeyframes setValue: 0.0 atTime: 0.0];
  PASS_EQUAL(around(0.05, 1.0), @"RGBY", "back in a wide frame it is whole");
}

/* The viewer has any size; a picture with an odd number of rows had
 * rubbish in the last one. */
static void checkViewerSizes(BOOL fills, BOOL effect)
{
  VEClip *clip = film(1080, 1920, VETestShapeMP4(1080, 1920), 1080, 1920);
  clip.fillsFrame = fills;
  if (effect)
    [clip.effects addObject:
      [VEEffect effectWithID: @"contrast" params: @{ @"level": @1.2 }]];
  VEClip *title =
    [[VEClip titleClipWithText: @"A" durationSeconds: 2.0] autorelease];
  [[project.timeline trackForKind: VETrackKindTitles] addClip: title];
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  for (int size = 419; size <= 422; size++)
    {
      [engine setPreviewSize: NSMakeSize(size, size)];
      NSImage *image = [engine renderFrameAtTime: 1.0];
      NSBitmapImageRep *rep = (NSBitmapImageRep *)
        [[image representations] firstObject];
      /* White, or black where the sizes do not come out even. */
      int colour = 0;
      for (NSInteger y = [rep pixelsHigh] - 3; y < [rep pixelsHigh]; y++)
        for (NSInteger x = 0; x < [rep pixelsWide]; x++)
          {
            const unsigned char *p =
              [rep bitmapData] + y * [rep bytesPerRow] + 4 * x;
            colour = MAX(colour, MAX(p[0], MAX(p[1], p[2]))
                                 - MIN(p[0], MIN(p[1], p[2])));
          }
      PASS(colour < 40, "%s%s at %d there is no rubbish below (%d)",
           fills ? "filled" : "fitted", effect ? " with an effect" : "",
           size, colour);
    }
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  checkShape("a 4:3 picture", 320, 180, 240, 180);
  checkShape("an upright picture", 320, 180, 90, 160);
  checkShape("a wide picture in an upright film", 180, 320, 320, 180);
  checkNewFrame();
  for (int i = 0; i < 4; i++)
    checkViewerSizes(i / 2, i % 2);
  VETestCleanupFixtures();
  [arp release];
  return 0;
}
