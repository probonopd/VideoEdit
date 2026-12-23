/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A disk that is taken away while the film plays or is exported. The film
 * goes on without it, the export says what is missing instead of writing a
 * film with black in it.
 */

#import <AppKit/AppKit.h>

#import "Testing.h"
#import "../../Engine/VEExportTask.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

static NSString *disk;
static NSString *away;

static void unplug(void)
{
  rename([disk fileSystemRepresentation], [away fileSystemRepresentation]);
}

static void plugIn(void)
{
  rename([away fileSystemRepresentation], [disk fileSystemRepresentation]);
}

static double brightness(NSData *picture)
{
  const unsigned char *p = [picture bytes];
  double sum = 0.0;
  for (NSUInteger i = 0; i < [picture length]; i++)
    sum += p[i];
  return [picture length] ? sum / [picture length] : -1.0;
}

static VEProject *film(double seconds)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = 640;
  project.settings.height = 360;
  for (int i = 0; i < 3; i++)
    {
      VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
      asset.fileURL = [NSURL fileURLWithPath:
        [disk stringByAppendingPathComponent:
          [NSString stringWithFormat: @"file%d.mp4", i]]];
      asset.durationSeconds = 40.0;
      asset.hasAudio = YES;
      [project addAsset: asset];
      VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
      clip.sourceOut = seconds;
      [project.timeline appendClipsToMain: @[ clip ]];
    }
  return project;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  disk = [VETestFixtureDir() stringByAppendingPathComponent: @"disk"];
  away = [VETestFixtureDir() stringByAppendingPathComponent: @"away"];
  [[NSFileManager defaultManager] createDirectoryAtPath: disk
    withIntermediateDirectories: YES attributes: nil error: NULL];
  for (int i = 0; i < 3; i++)
    VETestRunShell([NSString stringWithFormat:
      @"ffmpeg -nostdin -v error -y -f lavfi -i "
      @"testsrc2=s=1280x720:r=25:d=40 -f lavfi -i sine=d=40 -c:v libx264 "
      @"-preset ultrafast -b:v 6M -pix_fmt yuv420p -c:a aac "
      @"'%@/file%d.mp4'", disk, i]);

  VEProject *project = film(4.0);
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  [engine setPreviewSize: NSMakeSize(320.0, 180.0)];
  [engine renderFrameAtTime: 1.0];
  unplug();
  NSDate *start = [NSDate date];
  int pictures = 0;
  for (int frame = 26; frame < 290; frame += 4)
    pictures += [engine renderFrameAtTime: frame / 25.0] != nil;
  double took = -[start timeIntervalSinceNow];
  PASS(pictures > 0, "without its disk the film goes on (%d of 66 pictures "
       "in %.1f s)", pictures, took);
  [NSThread sleepForTimeInterval: 2.1];
  double sign = brightness(VETestEnginePicture(engine, 6.0, 320, 180));
  PASS([engine.clipIDsWithoutMedia count] == 3 && sign > 20.0 && sign < 100.0,
       "a moment later its clips are shown as missing (%d, %.0f)",
       (int) [engine.clipIDsWithoutMedia count], sign);
  NSError *error = nil;
  NSString *path = VETestExport(project, @"film.mp4", @{}, &error);
  PASS(path == nil && [[error localizedDescription]
         rangeOfString: @"file0.mp4"].location != NSNotFound,
       "an export says which files are missing: %s",
       [[error localizedDescription] UTF8String]);
  plugIn();
  [NSThread sleepForTimeInterval: 2.1];
  double back = brightness(VETestEnginePicture(engine, 6.0, 320, 180));
  PASS([engine.clipIDsWithoutMedia count] == 0 && back > 40.0,
       "when the disk is back, so is the film (%.0f)", back);

  /* In the middle of an export, before the second file is needed. */
  error = nil;
  [NSTimer scheduledTimerWithTimeInterval: 2.5
    target: [NSBlockOperation blockOperationWithBlock: ^{ unplug(); }]
    selector: @selector(start) userInfo: nil repeats: NO];
  project = film(40.0);
  start = [NSDate date];
  path = VETestExport(project, @"cut.mp4", @{ VETestTimeoutKey: @200 },
                      &error);
  took = -[start timeIntervalSinceNow];
  PASS(path == nil && [[error localizedDescription]
         rangeOfString: @"file1.mp4"].location != NSNotFound,
       "an export whose disk goes away fails and says what is missing "
       "(%.1f s): %s", took, [[error localizedDescription] UTF8String]);
  plugIn();

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
