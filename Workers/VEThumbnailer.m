/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEThumbnailer.h"
#import "VEToolLocator.h"
#import "VEWaveformStore.h"
#import "VEProbeWorker.h"
#import "VEThumbnailCache.h"
#import "NSTask+VELaunch.h"

@implementation VEThumbnailer

- (BOOL)generateThumbnailForAsset:(VEMediaAsset *)asset
                            error:(NSError **)error
{
  if (!asset.fileURL || !asset.uniqueID)
    {
      if (error)
        *error = [NSError errorWithDomain: VEImportErrorDomain
                                     code: VEImportErrorAnalysisFailed
                                 userInfo: @{
            NSLocalizedDescriptionKey:
              _(@"A thumbnail could not be created for this media.")
          }];
      return NO;
    }

  NSString *cacheDir = [VEThumbnailCache cacheDirectory];
  if (!cacheDir)
    {
      if (error)
        *error = [NSError errorWithDomain: VEImportErrorDomain
                                     code: VEImportErrorAnalysisFailed
                                 userInfo: @{
           NSLocalizedDescriptionKey:
             _(@"A thumbnail cache directory could not be located.")
           }];
      return NO;
    }
  NSString *targetPath = [[cacheDir stringByAppendingPathComponent:
                                         asset.uniqueID]
            stringByAppendingPathExtension: @"png"];

  /* Grab the middle frame for videos; still images are read directly.
   * The picture keeps its shape within a square, upright ones are no
   * larger than wide ones. */
  NSMutableArray *arguments = [NSMutableArray arrayWithArray:
                                    @[ @"-nostdin", @"-y", @"-v", @"quiet" ]];
  if (asset.mediaType == VEMediaTypeVideo && asset.durationSeconds > 0)
    {
      [arguments addObjectsFromArray:
                      @[ @"-ss",
                         [NSString stringWithFormat: @"%.3f",
                             asset.durationSeconds / 2.0] ]];
    }
  [arguments addObjectsFromArray:
                  @[ @"-i", asset.fileURL.path,
                     @"-frames:v", @"1",
                     @"-vf", @"scale=320:320:force_original_aspect_ratio=decrease",
                     /* Ten bits per colour would make a 16 bit PNG. */
                     @"-pix_fmt", @"rgba" ]];

  /* Write to a temporary name and rename atomically; the cache dir then
   * only ever contains finished PNGs, never partial files. The temp name
   * keeps the .png extension because ffmpeg infers the muxer from it. */
  NSString *tmpPath = [cacheDir stringByAppendingPathComponent:
          [NSString stringWithFormat: @"%@.%d.tmp.png",
              asset.uniqueID, (int) getpid()]];
  [arguments addObjectsFromArray: @[ tmpPath ]];

  NSString *ffmpeg = [VEToolLocator pathOfExecutable: @"ffmpeg"];
  if (ffmpeg == nil)
    return NO;

  NSTask *task = [[NSTask new] autorelease];
  task.launchPath = ffmpeg;
  task.arguments = arguments;
  task.standardOutput = [NSFileHandle fileHandleWithNullDevice];
  task.standardError = [NSFileHandle fileHandleWithNullDevice];
  [task launchRegistered];
  [task waitUntilExit];

  NSFileManager *fm = [NSFileManager defaultManager];
  BOOL ok = [task terminationStatus] == 0
            && [fm fileExistsAtPath: tmpPath];
  if (ok)
    {
      [fm removeItemAtPath: targetPath error: nil];
      ok = [fm moveItemAtPath: tmpPath toPath: targetPath error: nil];
      if (!ok)
        [fm removeItemAtPath: tmpPath error: nil];
    }
  else
    {
      [fm removeItemAtPath: tmpPath error: nil];
    }

  if (!ok)
    {
      if (error)
        *error = [NSError errorWithDomain: VEImportErrorDomain
                                     code: VEImportErrorAnalysisFailed
                                 userInfo: @{
            NSLocalizedDescriptionKey:
              _(@"A preview picture could not be created for this media.")
          }];
      return NO;
    }

  asset.thumbnailPath = targetPath;
  return YES;
}

@end
