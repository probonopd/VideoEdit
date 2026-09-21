/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Scrubbing back and forth over the same stretch has to feel immediate:
 * a picture that was made once is shown again without decoding it again
 * (SPEC 25). It must never show what the film looked like before an
 * edit, and the cache must not grow without end. */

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

static NSColor *centre(NSImage *image)
{
  NSBitmapImageRep *rep = VETestBitmapOf(image);
  return [[rep colorAtX: rep.pixelsWide / 2 y: rep.pixelsHigh / 2]
           colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 640;
  settings.height = 360;
  VEProject *project = [VEProject new];
  project.settings = settings;

  VEMediaAsset *red = [VEMediaAsset new];
  red.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  red.durationSeconds = 2.0;
  [project addAsset: red];
  VEMediaAsset *blue = [VEMediaAsset new];
  blue.fileURL = [NSURL fileURLWithPath: VETestBlueMP4()];
  blue.durationSeconds = 2.0;
  [project addAsset: blue];

  VEClip *clip = [VEClip clipWithAssetID: red.uniqueID];
  clip.sourceIn = 0.0;
  clip.sourceOut = 2.0;
  /* Slightly see-through, so the clip carries the opacity filter that
   * the inspector's slider changes in place. */
  clip.opacity = 0.9;
  [project.timeline appendClipsToMain: @[ clip ]];

  VEMLTEngine *engine = [VEMLTEngine new];
  [engine synchronizeWithProject: project error: NULL];
  [engine setPreviewSize: NSMakeSize(640, 360)];

  /* --- a picture made once comes back at once --- */
  NSDate *start = [NSDate date];
  NSImage *first = [engine renderFrameAtTime: 1.0];
  NSTimeInterval made = -[start timeIntervalSinceNow];
  start = [NSDate date];
  NSImage *again = [engine renderFrameAtTime: 1.0];
  NSTimeInterval shown = -[start timeIntervalSinceNow];
  PASS(first != nil && again != nil, "the picture is made");
  PASS(shown < made / 4.0,
       "and shown again without making it again (%.1f ms, first %.1f ms)",
       shown * 1000.0, made * 1000.0);
  PASS([centre(again) redComponent] > 0.5, "it is the same picture");

  /* The caller gets a picture it does not own, like from any other
   * method of this name; the engine only keeps its own reference. */
  {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSImage *kept = [[engine renderFrameAtTime: 1.2] retain];
    [pool release];
    PASS([kept retainCount] == 2,
         "a picture belongs to the caller only while it keeps it (%lu)",
         (unsigned long)[kept retainCount]);
    [kept release];
  }

  /* --- never a picture from before an edit --- */
  [engine updateOpacity: 0.0 onClipWithID: clip.uniqueID];
  NSColor *faded = centre([engine renderFrameAtTime: 1.0]);
  PASS([faded redComponent] < 0.2,
       "a clip turned invisible is not shown from the cache (%.2f)",
       [faded redComponent]);
  [engine updateOpacity: 0.9 onClipWithID: clip.uniqueID];

  [clip replaceSourceWithAssetID: blue.uniqueID];
  [engine synchronizeWithProject: project error: NULL];
  NSColor *replaced = centre([engine renderFrameAtTime: 1.0]);
  PASS([replaced blueComponent] > 0.5 && [replaced redComponent] < 0.3,
       "a clip given other media shows the new media (%.2f, %.2f)",
       [replaced redComponent], [replaced blueComponent]);

  /* --- a smaller viewer gets smaller pictures --- */
  [engine setPreviewSize: NSMakeSize(320, 180)];
  NSImage *small = [engine renderFrameAtTime: 1.0];
  PASS([small size].width <= 320.0,
       "a picture for a smaller viewer is made for it (%.0f wide)",
       [small size].width);

  /* --- the cache stays within its bounds --- */
  [engine setPreviewSize: NSMakeSize(640, 360)];
  for (int i = 0; i < 50; i++)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      [engine renderFrameAtTime: i * 0.04];
      [pool release];
    }
  NSUInteger bytes = [engine frameCacheByteCount];
  PASS(bytes > 0 && bytes <= [engine frameCacheByteLimit],
       "the cache keeps what fits and no more (%lu of %lu bytes)",
       (unsigned long)bytes, (unsigned long)[engine frameCacheByteLimit]);

  [engine release];
  [clip release];
  [project release];
  [red release];
  [blue release];
  VETestCleanupFixtures();
  [arp release];
  return 0;
}
