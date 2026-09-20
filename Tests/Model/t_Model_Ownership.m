/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Editing makes and drops model objects constantly - every undo, every
 * rebuild of the inspector, every reload of the timeline. What they own
 * has to go with them, or a long session grows without bound. The live
 * object count has to return to where it started. */

#import <Foundation/Foundation.h>
#import <Foundation/NSDebug.h>
#import "Testing.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEEffect.h"
#import "VEKeyframes.h"

/* Live instances of a class, counting only what has really been freed. */
static int liveCount(Class cls)
{
  return GSDebugAllocationCount(cls);
}

#define PASS_NO_GROWTH(cls, before, desc) \
  do { int after_ = liveCount(cls); \
       PASS(after_ <= (before), \
            "%s (%d live before, %d after)", desc, (before), after_); } while (0)

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  GSDebugAllocationActive(YES);

  /* Warm up, so one-off allocations do not count as growth. */
  [[[VEProject alloc] init] release];

  int projects = liveCount([VEProject class]);
  int timelines = liveCount([VETimeline class]);
  int tracks = liveCount([VETrack class]);
  int clips = liveCount([VEClip class]);
  int assets = liveCount([VEMediaAsset class]);
  int keyframes = liveCount([VEKeyframes class]);
  int effects = liveCount([VEEffect class]);

  for (int i = 0; i < 50; i++)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];

      VEProject *project = [[VEProject alloc] init];
      VEMediaAsset *asset = [[VEMediaAsset alloc] init];
      asset.name = @"clip.mp4";
      [project addAsset: asset];

      VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
      clip.sourceOut = 3.0;
      [clip.effects addObject:
        [[[VEEffect alloc] init] autorelease]];
      [clip.volumeKeyframes setValue: 0.5 atTime: 1.0];
      [project.timeline appendClipsToMain: @[ clip ]];

      VEClip *copy = [[clip copy] autorelease];
      (void)copy;

      [clip release];
      [asset release];
      [project release];
      [pool release];
    }

  PASS_NO_GROWTH([VEProject class], projects, "projects are freed");
  PASS_NO_GROWTH([VETimeline class], timelines, "timelines are freed");
  PASS_NO_GROWTH([VETrack class], tracks, "tracks are freed");
  PASS_NO_GROWTH([VEClip class], clips, "clips are freed");
  PASS_NO_GROWTH([VEMediaAsset class], assets, "assets are freed");
  PASS_NO_GROWTH([VEKeyframes class], keyframes,
                 "the keyframes of a clip go with it");
  PASS_NO_GROWTH([VEEffect class], effects,
                 "the effects of a clip go with it");

  [arp release];
  return 0;
}
