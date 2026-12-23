/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* VEThumbnailer contract: a valid PNG lands in the Thumbnails cache under
 * the asset ID, loads as an NSImage, no temporary files are left behind and
 * rerunning regenerates the file. */

#include <fcntl.h>
#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "VEMediaAsset.h"
#import "VEProbeWorker.h"
#import "VEThumbnailer.h"
#import "VEWaveformStore.h"
#import "VETestFixtures.h"

static int openFiles(void)
{
  int count = 0;
  for (int file = 0; file < 1024; file++)
    count += fcntl(file, F_GETFD) != -1;
  return count;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* Keep every cache write inside the fixture tree. */
  [VEWaveformStore setCacheBaseDirectory:
        [WEFixtureDir() stringByAppendingPathComponent: @"Cache"]];

  /* --- thumbnail for a video file --- */
  {
    VEMediaAsset *asset = [VEMediaAsset new];
    asset.fileURL = [NSURL fileURLWithPath: WEVideoWithSine()];
    PASS([VEProbeWorker new] != nil, "%s", "probe worker instantiable");
    VEProbeWorker *probe = [VEProbeWorker new];
    PASS([probe probeAsset: asset error: NULL], "%s", "video probed");

    VEThumbnailer *thumb = [VEThumbnailer new];
    NSError *error = nil;
    BOOL ok = [thumb generateThumbnailForAsset: asset error: &error];
    PASS(ok, "%s (%s)", "thumbnail generated",
         error ? error.localizedDescription.UTF8String : "-");
    PASS(asset.thumbnailPath != nil
         && [[NSFileManager defaultManager]
                  fileExistsAtPath: asset.thumbnailPath],
         "%s (%s)", "thumbnail file exists at asset path",
         asset.thumbnailPath.UTF8String);

    NSString *expectedName =
      [NSString stringWithFormat: @"%@.png", asset.uniqueID];
    NSString *expectedDir =
      [VEWaveformStore cacheDirectoryForKind: @"Thumbnails"];
    PASS([asset.thumbnailPath.lastPathComponent
            isEqualToString: expectedName],
         "%s", "thumbnail named after the asset ID");
    PASS([asset.thumbnailPath.stringByDeletingLastPathComponent
            isEqualToString: expectedDir],
         "%s", "thumbnail lives in the Thumbnails cache dir");

    NSData *pngData = [NSData dataWithContentsOfFile: asset.thumbnailPath];
    PASS(pngData.length > 0, "%s (%lu)", "nonzero size",
         (unsigned long) pngData.length);
    NSImage *image = [[NSImage alloc]
        initWithContentsOfFile: asset.thumbnailPath];
    PASS(image != nil && image.size.width > 0,
         "%s (%.0f)", "loads as NSImage with pixels",
         image ? image.size.width : 0.0);
    /* scale=320:-1 keeps the 4:3 source aspect at width 320. */
    PASS(image != nil && fabs(image.size.width - 320.0) < 2.0,
         "%s (%.0f)", "width scaled to 320",
         image ? image.size.width : 0.0);
    PASS(image.size.height > 200 && image.size.height < 250,
         "%s (%.0f)", "height keeps source aspect ratio",
         image.size.height);

    /* No tmp litter next to the final PNG. */
    NSArray *dirContents = [[NSFileManager defaultManager]
          contentsOfDirectoryAtPath:
                asset.thumbnailPath.stringByDeletingLastPathComponent
                                  error: nil];
    BOOL onlyPNGs = YES;
    for (NSString *entry in dirContents)
      if (![entry.pathExtension isEqual: @"png"])
        onlyPNGs = NO;
    PASS(onlyPNGs, "%s", "no tmp files left in cache dir");

    /* Rerun regenerates: still succeeds and the file stays valid. */
    NSDate *firstMtime = [[[[NSFileManager defaultManager]
          attributesOfItemAtPath: asset.thumbnailPath error: nil]
        objectForKey: NSFileModificationDate] copy];
    [NSThread sleepForTimeInterval: 1.1];
    NSError *error2 = nil;
    ok = [thumb generateThumbnailForAsset: asset error: &error2];
    NSDate *secondMtime = [[[NSFileManager defaultManager]
          attributesOfItemAtPath: asset.thumbnailPath error: nil]
        objectForKey: NSFileModificationDate];
    PASS(ok, "%s", "rerun succeeds");
    PASS(secondMtime != nil
         && [secondMtime compare: firstMtime] == NSOrderedDescending,
         "%s (%s -> %s)", "file was rewritten on rerun",
         firstMtime.description.UTF8String,
         secondMtime.description.UTF8String);
    NSImage *image2 =
      [[NSImage alloc] initWithContentsOfFile: asset.thumbnailPath];
    PASS(image2 != nil, "%s", "regenerated file still loads as NSImage");
  }

  /* --- thumbnail for a still image --- */
  {
    VEMediaAsset *asset = [VEMediaAsset new];
    asset.fileURL = [NSURL fileURLWithPath: WEPNG()];
    PASS([[VEProbeWorker new] probeAsset: asset error: NULL],
         "%s", "image probed");
    VEThumbnailer *thumb = [VEThumbnailer new];
    NSError *error = nil;
    PASS([thumb generateThumbnailForAsset: asset error: &error],
         "%s (%s)", "thumbnail of an image works too",
         error ? error.localizedDescription.UTF8String : "-");
    PASS(asset.thumbnailPath != nil
         && [[NSData dataWithContentsOfFile: asset.thumbnailPath] length] > 0,
         "%s", "image thumbnail exists with content");
  }

  /* A project has hundreds of files, and a process may open 1024. */
  {
    VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
    asset.fileURL = [NSURL fileURLWithPath: WEVideoWithSine()];
    [[[VEProbeWorker new] autorelease] probeAsset: asset error: NULL];
    int before = openFiles();
    for (int i = 0; i < 5; i++)
      {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        [[[VEThumbnailer new] autorelease] generateThumbnailForAsset: asset
                                                               error: NULL];
        [[[VEWaveformStore new] autorelease] generatePeaksForAsset: asset
                                                             error: NULL];
        [pool release];
      }
    int after = openFiles();
    PASS(after <= before + 2, "previews and waveforms leave no files open "
         "(%d before, %d after)", before, after);
  }

  WECleanupFixtures();
  [arp release];
  return 0;
}
