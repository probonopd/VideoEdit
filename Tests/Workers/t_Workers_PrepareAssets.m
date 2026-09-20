/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A project opened from disk carries assets but no thumbnails or
 * waveforms: those live in caches that another machine, another user or a
 * cleared cache does not have. The import queue makes the missing ones in
 * the background so the library shows pictures instead of placeholders
 * (SPEC 6). */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "VEMediaAsset.h"
#import "VEProbeWorker.h"
#import "VEImportQueue.h"
#import "VEWaveformStore.h"
#import "VEWaveformCache.h"
#import "VETestFixtures.h"

static void runUntil(BOOL *flag, NSTimeInterval seconds)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while (!*flag && [deadline timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop]
        runMode: NSDefaultRunLoopMode
        beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    }
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  [VEWaveformStore setCacheBaseDirectory:
    [WEFixtureDir() stringByAppendingPathComponent: @"Cache"]];

  VEMediaAsset *asset = [VEMediaAsset new];
  asset.fileURL = [NSURL fileURLWithPath: WEVideoWithSine()];
  VEProbeWorker *probe = [VEProbeWorker new];
  PASS([probe probeAsset: asset error: NULL], "the asset is probed");
  PASS(asset.thumbnailPath == nil,
       "an asset from a saved project has no thumbnail yet");

  __block BOOL done = NO;
  VEImportQueue *queue = [VEImportQueue new];
  [queue prepareAssets: @[ asset ]
            completion: ^(NSArray<VEMediaAsset *> *prepared) {
              (void)prepared;
              done = YES;
            }];
  runUntil(&done, 30.0);

  PASS(done, "preparing the assets finishes");
  PASS(asset.thumbnailPath != nil
       && [[NSFileManager defaultManager]
            fileExistsAtPath: asset.thumbnailPath],
       "the thumbnail is there afterwards");
  PASS([[VEWaveformCache sharedCache] waveformDataForAsset: asset] != nil,
       "and the waveform of its audio");

  /* Assets that already have their pictures are left alone. */
  NSString *path = [asset.thumbnailPath copy];
  done = NO;
  [queue prepareAssets: @[ asset ]
            completion: ^(NSArray<VEMediaAsset *> *prepared) {
              (void)prepared;
              done = YES;
            }];
  runUntil(&done, 30.0);
  PASS_EQUAL(asset.thumbnailPath, path,
             "a second run keeps the thumbnail that is already there");
  [path release];

  [queue release];
  [probe release];
  [asset release];
  WECleanupFixtures();
  [arp release];
  return 0;
}
