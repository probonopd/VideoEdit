/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A Full HD film with an overlay and a title has 40 ms for each of its 25
 * pictures a second, and reading the two videos takes most of that. What
 * the engine does on top is counted in time of the processor and against
 * the time that reading alone takes, so that it can be said of a slow or
 * busy machine too.
 */

#import <AppKit/AppKit.h>

#include <sys/resource.h>

#import "Testing.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "VETestFixtures.h"

static NSColor *middle(NSImage *image)
{
  NSBitmapImageRep *rep = (NSBitmapImageRep *) [[image representations]
                                                 objectAtIndex: 0];
  return [rep colorAtX: [rep pixelsWide] / 4 y: [rep pixelsHigh] / 4];
}

static double secondsUsed(int who)
{
  struct rusage usage;
  getrusage(who, &usage);
  return usage.ru_utime.tv_sec + usage.ru_stime.tv_sec
         + (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  NSString *path =
    [VETestFixtureDir() stringByAppendingPathComponent: @"hd.mp4"];
  VETestRunShell([NSString stringWithFormat:
    @"ffmpeg -nostdin -v error -y -f lavfi -i "
    @"testsrc2=s=1920x1080:r=25:d=3,drawbox=w=960:h=540:color=0x4060C0:t=fill "
    @"-c:v libx264 -preset fast -g 25 -b:v 12M -pix_fmt yuv420p "
    @"-colorspace bt709 '%@'", path]);

  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = 1920;
  project.settings.height = 1080;
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.durationSeconds = 3.0;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = 3.0;
  [project.timeline appendClipsToMain: @[ clip ]];
  VEClip *overlay = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  overlay.sourceOut = 3.0;
  [overlay.scaleKeyframes setValue: 0.3 atTime: 0.0];
  [[project.timeline trackForKind: VETrackKindOverlay] addClip: overlay];
  VEClip *title =
    [[VEClip titleClipWithText: @"Title" durationSeconds: 3.0] autorelease];
  NSMutableDictionary *payload =
    [[title.titlePayload mutableCopy] autorelease];
  payload[VETitleBackgroundAlphaKey] = @0.0;
  title.titlePayload = payload;
  [[project.timeline trackForKind: VETrackKindTitles] addClip: title];

  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  [engine setPreviewSize: NSMakeSize(960.0, 540.0)];
  [engine renderFrameAtTime: 0.0];
  double before = secondsUsed(RUSAGE_SELF);
  NSTimeInterval start = [NSDate timeIntervalSinceReferenceDate];
  for (int frame = 1; frame <= 50; frame++)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      [engine renderFrameAtTime: frame / 25.0];
      [pool release];
    }
  double cost = (secondsUsed(RUSAGE_SELF) - before) * 1000.0 / 50.0;
  double took =
    ([NSDate timeIntervalSinceReferenceDate] - start) * 1000.0 / 50.0;
  before = secondsUsed(RUSAGE_CHILDREN);
  VETestRunShell([NSString stringWithFormat:
    @"ffmpeg -nostdin -v error -i '%@' -f null -", path]);
  double reading =
    (secondsUsed(RUSAGE_CHILDREN) - before) * 1000.0 / 75.0 * 2.0;
  PASS(cost < reading * 1.9, "an overlay and a title cost %.1f ms a picture, "
       "%.1f ms of it for reading (%.1f ms by the clock)", cost, reading,
       took);

  /* The way it is scaled must not show in the colours. */
  NSColor *small = middle([engine renderFrameAtTime: 2.5]);
  [engine setPreviewSize: NSMakeSize(1920.0, 1080.0)];
  NSColor *whole = middle([engine renderFrameAtTime: 2.5]);
  double difference =
    MAX(fabs([small redComponent] - [whole redComponent]),
        MAX(fabs([small greenComponent] - [whole greenComponent]),
            fabs([small blueComponent] - [whole blueComponent]))) * 255.0;
  PASS(difference < 3.0 && fabs([small redComponent] * 255.0 - 0x40) < 6.0
       && fabs([small blueComponent] * 255.0 - 0xC0) < 6.0,
       "the small picture has the colours of the large one (%.0f %.0f %.0f, "
       "off by %.1f)", [small redComponent] * 255.0,
       [small greenComponent] * 255.0, [small blueComponent] * 255.0,
       difference);

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
