/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A film of many files and titles has to fit into a computer with 4 GB:
 * what the engine needs depends on what plays at once, not on how much
 * there is in the film.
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
#import "VETestMeasure.h"

/* The most this process ever used, in MB. */
static double most(void)
{
  struct rusage usage;
  getrusage(RUSAGE_SELF, &usage);
  return usage.ru_maxrss / 1024.0;
}

static VEProject *newProject(void)
{
  VEProject *project = [VEProject new];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = 1920;
  project.settings.height = 1080;
  return project;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine setPreviewSize: NSMakeSize(640.0, 360.0)];

  VEProject *titles = [newProject() autorelease];
  for (int i = 0; i < 30; i++)
    {
      VEClip *title = [[VEClip titleClipWithText:
        [NSString stringWithFormat: @"Title %d", i] durationSeconds: 1.0]
        autorelease];
      title.timelineStart = i;
      [[titles.timeline trackForKind: VETrackKindTitles] addClip: title];
    }
  double before = most();
  [engine synchronizeWithProject: titles error: NULL];
  double used = most() - before;
  PASS(used < 250.0, "a film with thirty titles is built with %.0f MB", used);

  NSString *path =
    [VETestFixtureDir() stringByAppendingPathComponent: @"hd.mp4"];
  VETestRunShell([NSString stringWithFormat:
    @"ffmpeg -nostdin -v error -y -f lavfi -i testsrc2=s=1920x1080:r=25:d=2 "
    @"-c:v libx264 -preset fast -g 25 -pix_fmt yuv420p '%@'", path]);
  VEProject *project = [newProject() autorelease];
  NSMutableArray *clips = [NSMutableArray array];
  for (int i = 0; i < 16; i++)
    {
      NSString *name = [VETestFixtureDir() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"file%d.mp4", i]];
      [[NSFileManager defaultManager] createSymbolicLinkAtPath: name
                                           withDestinationPath: path
                                                         error: NULL];
      VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
      asset.fileURL = [NSURL fileURLWithPath: name];
      asset.durationSeconds = 2.0;
      [project addAsset: asset];
      VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
      clip.sourceOut = 2.0;
      [clips addObject: clip];
    }
  [project.timeline appendClipsToMain: clips];
  before = most();
  [engine synchronizeWithProject: project error: NULL];
  int pictures = 0;
  for (int frame = 0; frame < 800; frame += 10)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      pictures += [engine renderFrameAtTime: frame / 25.0] != nil;
      [pool release];
    }
  used = most() - before;
  PASS(pictures == 80 && used < 450.0,
       "a film of sixteen Full HD files plays with %.0f MB", used);

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
