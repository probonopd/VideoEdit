/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Subtitles are burned into the picture, in the preview and therefore in
 * the export: the graph carries the subtitle filter with a file the
 * engine writes, and a frame inside a subtitle's time shows more than
 * the bare clip does. */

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
#import "../../Model/VESubtitle.h"
#import "VETestFixtures.h"

static VEProject *projectWithSubtitles(BOOL withSubtitles)
{
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 640;
  settings.height = 360;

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
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];

  if (withSubtitles)
    {
      VESubtitle *subtitle =
        [VESubtitle subtitleWithStart: 0.2
                                  end: 1.8
                                 text: @"WWWWWWWWWW"];
      [project addSubtitle: subtitle];
      [subtitle release];
    }
  return [project autorelease];
}

/* How much of the frame is close to white, which is what the subtitle
 * text is drawn in. */
static double whiteShare(NSImage *image)
{
  NSBitmapImageRep *rep = VETestBitmapOf(image);
  if (rep == nil)
    rep = [NSBitmapImageRep imageRepWithData: [image TIFFRepresentation]];
  unsigned char *bytes = [rep bitmapData];
  NSInteger width = [rep pixelsWide], height = [rep pixelsHigh];
  NSInteger rowBytes = [rep bytesPerRow], samples = [rep samplesPerPixel];
  NSInteger white = 0;
  for (NSInteger y = 0; y < height; y++)
    {
      unsigned char *row = bytes + y * rowBytes;
      for (NSInteger x = 0; x < width; x++)
        {
          unsigned char *pixel = row + x * samples;
          if (pixel[0] > 200 && pixel[1] > 200 && pixel[2] > 200)
            white++;
        }
    }
  return (double) white / (double) (width * height);
}

static NSImage *frameAt(VEProject *project, double time)
{
  VEMLTEngine *engine = [VEMLTEngine new];
  NSError *error = nil;
  if (![engine synchronizeWithProject: project error: &error])
    {
      [engine release];
      return nil;
    }
  [engine setPreviewSize: NSMakeSize(640, 360)];
  NSImage *frame = [[engine renderFrameAtTime: time] retain];
  [engine release];
  return [frame autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  NSImage *plain = frameAt(projectWithSubtitles(NO), 1.0);
  PASS(plain != nil, "a film without subtitles renders");

  VEProject *subtitled = projectWithSubtitles(YES);
  NSImage *withText = frameAt(subtitled, 1.0);
  PASS(withText != nil, "and one with them");

  double before = whiteShare(plain);
  double after = whiteShare(withText);
  PASS(after > before + 0.001,
       "the subtitle is in the picture while it lasts (%.4f against %.4f)",
       after, before);

  /* Before it starts the picture is the bare film again. */
  NSImage *early = frameAt(subtitled, 0.05);
  PASS(fabs(whiteShare(early) - before) < 0.002,
       "and gone again outside its time (%.4f)", whiteShare(early));

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
