/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Recordings of a screen have any size, and the viewer shows them at any
 * other. Every line and every column has the colours of the file, down to
 * the last one.
 */

#import <AppKit/AppKit.h>

#import "Testing.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

/* The colour of the files. */
static const int kColour[3] = { 0xC0, 0x60, 0x30 };

/* The first and the last pixel of a clip in a frame of this size. Beside
 * black the outermost one may be mixed; at the rim of the frame it is not. */
static void range(double from, double to, int size, int *first, int *last)
{
  *first = from < 0.5 ? 0 : (int) ceil(from) + 1;
  *last = to > size - 0.5 ? size - 1 : (int) floor(to) - 2;
}

/* The largest difference from the colour where the clip is, and the pixel
 * that has it. The size is that of the picture, in a frame of its width. */
static int worst(NSData *picture, int width, NSSize size, NSRect part,
                 int *atX, int *atY)
{
  int left, right, top, bottom;
  range(NSMinX(part), NSMaxX(part), (int) size.width, &left, &right);
  range(NSMinY(part), NSMaxY(part), (int) size.height, &top, &bottom);
  const unsigned char *p = [picture bytes];
  int most = 0;
  for (int y = top; y <= bottom; y++)
    for (int x = left; x <= right; x++)
      for (int i = 0; i < 3; i++)
        {
          int off = abs(p[(y * width + x) * 3 + i] - kColour[i]);
          if (off > most)
            {
              most = off;
              *atX = x;
              *atY = y;
            }
        }
  return most;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  const int files[][2] = { { 1280, 800 }, { 1366, 768 }, { 1600, 1000 },
    { 666, 420 }, { 1918, 1078 }, { 1920, 1080 }, { 1080, 1920 } };
  const int previews[][2] = { { 960, 540 }, { 720, 405 }, { 627, 352 },
    { 480, 270 }, { 469, 264 }, { 312, 176 }, { 240, 135 }, { 156, 87 } };
  for (int i = 0; i < 7; i++)
    {
      int w = files[i][0], h = files[i][1];
      NSString *path = [VETestFixtureDir() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"%dx%d.mp4", w, h]];
      VETestRunShell([NSString stringWithFormat:
        @"ffmpeg -nostdin -v error -y -f lavfi -i color=0x%02X%02X%02X:"
        @"s=%dx%d:r=25:d=1,format=gbrp -vf scale=out_color_matrix=bt709:"
        @"out_range=tv -c:v libx264 -preset ultrafast -pix_fmt yuv420p "
        @"-colorspace bt709 '%@'", kColour[0], kColour[1], kColour[2], w, h,
        path]);
      VEProject *project = [[VEProject new] autorelease];
      project.settings = [VEProjectSettings defaultSettings];
      project.settings.fps = 25.0;
      project.settings.width = 1920;
      project.settings.height = 1080;
      VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
      asset.fileURL = [NSURL fileURLWithPath: path];
      asset.durationSeconds = 1.0;
      [project addAsset: asset];
      VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
      clip.sourceOut = 1.0;
      [project.timeline appendClipsToMain: @[ clip ]];
      VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
      [engine synchronizeWithProject: project error: NULL];
      for (int j = 0; j < 8; j++)
        {
          NSAutoreleasePool *pool = [NSAutoreleasePool new];
          int width = previews[j][0], height = previews[j][1];
          [engine setPreviewSize: NSMakeSize(width, height)];
          /* The engine may give a pixel less than it was asked for. */
          NSSize size = [[engine renderFrameAtTime: 0.4] size];
          NSData *picture =
            VETestEnginePicture(engine, 0.4, width, height);
          double scale = MIN(size.width / w, size.height / h);
          NSRect part = NSMakeRect((size.width - w * scale) / 2.0,
                                   (size.height - h * scale) / 2.0,
                                   w * scale, h * scale);
          int x = -1, y = -1;
          int off = worst(picture, width, size, part, &x, &y);
          PASS(size.width > 0.0 && off <= 6, "%dx%d shown at %dx%d has its colour everywhere "
               "(off by %d, at %d %d)", w, h, (int) size.width,
               (int) size.height, off, x, y);
          [pool release];
        }
    }
  VETestCleanupFixtures();
  [arp release];
  return 0;
}
