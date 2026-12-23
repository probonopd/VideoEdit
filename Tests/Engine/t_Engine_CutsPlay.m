/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A film does not stop at a cut to another file: while one clip plays, the
 * next one is made ready.
 */

#import <AppKit/AppKit.h>

#import "Testing.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

static VEMLTEngine *newEngine(VEProject *project)
{
  VEMLTEngine *engine = [VEMLTEngine new];
  [engine synchronizeWithProject: project error: NULL];
  [engine setPreviewSize: NSMakeSize(640.0, 360.0)];
  return engine;
}

static double timeOf(VEMLTEngine *engine, double at)
{
  NSTimeInterval start = [NSDate timeIntervalSinceReferenceDate];
  [engine renderFrameAtTime: at];
  return ([NSDate timeIntervalSinceReferenceDate] - start) * 1000.0;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = 1280;
  project.settings.height = 720;
  /* One key picture for the whole file, as recordings of a screen have:
   * everything before the first picture of a clip has to be decoded. */
  NSMutableArray *clips = [NSMutableArray array];
  for (int i = 0; i < 2; i++)
    {
      NSString *path = [VETestFixtureDir() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"file%d.mp4", i]];
      VETestRunShell([NSString stringWithFormat:
        @"ffmpeg -nostdin -v error -y -f lavfi -i "
        @"testsrc2=s=1280x720:r=25:d=10,hue=h=%d -c:v libx264 -preset fast "
        @"-g 1000 -pix_fmt yuv420p '%@'", i * 90, path]);
      VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
      asset.fileURL = [NSURL fileURLWithPath: path];
      asset.durationSeconds = 10.0;
      [project addAsset: asset];
      VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
      clip.sourceIn = 6.0;
      clip.sourceOut = 9.0;
      [clips addObject: clip];
    }
  [project.timeline appendClipsToMain: clips];

  /* What it takes without the clip before it. */
  VEMLTEngine *engine = newEngine(project);
  double jump = timeOf(engine, 3.0);
  NSData *expected = VETestEnginePicture(engine, 3.0, 640, 360);
  [engine release];

  engine = newEngine(project);
  timeOf(engine, 1.0);
  NSDate *start = [NSDate date];
  double longest = 0.0;
  for (int frame = 26; frame < 85; frame++)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      [NSThread sleepUntilDate:
        [start dateByAddingTimeInterval: (frame - 25) / 25.0]];
      double took = timeOf(engine, frame / 25.0);
      if (frame >= 75)
        longest = MAX(longest, took);
      [pool release];
    }
  PASS(longest < jump / 2.0, "the first pictures after a cut take %.0f ms at "
       "most, not %.0f", longest, jump);
  double difference = VETestPictureDifference(
    VETestEnginePicture(engine, 3.0, 640, 360), expected);
  PASS(difference < 1.0, "and show the same (%.2f)", difference);

  /* Play where the film stood still. The picture there is in the cache, the
   * decoder is somewhere else. */
  [engine release];
  engine = newEngine(project);
  timeOf(engine, 2.0);
  timeOf(engine, 2.04);
  timeOf(engine, 2.9);
  timeOf(engine, 2.0);
  [engine startAudioPlaybackAtTime: 2.0];
  longest = 0.0;
  for (int frame = 50; frame < 60; frame++)
    {
      double took = timeOf(engine, frame / 25.0);
      longest = MAX(longest, took);
    }
  [engine stopAudioPlayback];
  PASS(longest < jump / 2.0, "the first pictures after Play take %.0f ms at "
       "most", longest);

  /* A change of the film, or its end, while something is being made
   * ready. */
  for (int i = 0; i < 6; i++)
    {
      timeOf(engine, 1.0);
      timeOf(engine, 1.04);
      if (i % 2)
        [engine synchronizeWithProject: project error: NULL];
      else
        {
          [engine release];
          engine = newEngine(project);
        }
    }
  difference = VETestPictureDifference(
    VETestEnginePicture(engine, 3.0, 640, 360), expected);
  PASS(difference < 1.0, "an edit in between does no harm (%.2f)", difference);
  [engine release];

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
