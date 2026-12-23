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
#include <unistd.h>

@implementation VEThumbnailer

/* One run of ffmpeg on that file. NO when it left no picture. */
- (BOOL)writePictureOfAsset:(VEMediaAsset *)asset
                     inFile:(NSString *)file
                     toPath:(NSString *)path
               keyframeOnly:(BOOL)keyframeOnly
{
  NSMutableArray *arguments = [NSMutableArray arrayWithArray:
                                    @[ @"-nostdin", @"-y", @"-v", @"quiet" ]];
  if (keyframeOnly)
    [arguments addObjectsFromArray: @[ @"-skip_frame", @"nokey" ]];
  if (asset.mediaType == VEMediaTypeVideo && asset.durationSeconds > 0)
    [arguments addObjectsFromArray:
                    @[ @"-ss",
                       [NSString stringWithFormat: @"%.3f",
                           asset.durationSeconds / 2.0] ]];
  /* The picture keeps its shape within a square, upright ones are no
   * larger than wide ones. */
  [arguments addObjectsFromArray:
                  @[ @"-i", file,
                     @"-an", @"-sn", @"-dn",
                     @"-frames:v", @"1",
                     @"-vf", @"scale=320:320:force_original_aspect_ratio=decrease",
                     /* Ten bits per colour would make a 16 bit PNG. */
                     @"-pix_fmt", @"rgba",
                     path ]];

  NSFileManager *fm = [NSFileManager defaultManager];
  [fm removeItemAtPath: path error: NULL];
  NSTask *task = [[NSTask new] autorelease];
  task.launchPath = [VEToolLocator pathOfExecutable: @"ffmpeg"];
  task.arguments = arguments;
  task.standardOutput = [NSFileHandle fileHandleWithNullDevice];
  task.standardError = [NSFileHandle fileHandleWithNullDevice];
  [task launchRegistered];
  [task waitForExit];
  /* Without a picture ffmpeg still ends with 0 and leaves an empty file
   * or none. */
  return [task terminationStatus] == 0
    && [[fm attributesOfItemAtPath: path error: NULL] fileSize] > 0;
}

- (BOOL)generateThumbnailForAsset:(VEMediaAsset *)asset
                            error:(NSError **)error
{
  /* Looked up once: undoing "Locate Media" takes the file from the asset
   * while this is at work. */
  NSString *file = [asset.fileURL path];
  if (file == nil || !asset.uniqueID)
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

  /* Write to a temporary name and rename atomically; the cache dir then
   * only ever contains finished PNGs, never partial files. The temp name
   * keeps the .png extension because ffmpeg infers the muxer from it. */
  NSString *tmpPath = [cacheDir stringByAppendingPathComponent:
          [NSString stringWithFormat: @"%@.%d.tmp.png",
              asset.uniqueID, (int) getpid()]];

  if ([VEToolLocator pathOfExecutable: @"ffmpeg"] == nil)
    return NO;

  /* Of a film the first keyframe from the middle on: to show the very
   * frame in the middle, every picture since the keyframe before it has to
   * be decoded, which in 4K with a keyframe every ten seconds takes three
   * seconds of processor time for a picture of 320 pixels. Only when no
   * keyframe follows (a stream with few of them) is the middle frame
   * itself taken, and at once in a short clip: there it is likely that
   * none follows, and what has to be decoded is two seconds at most. */
  BOOL isFilm = asset.mediaType == VEMediaTypeVideo
    && asset.durationSeconds >= 4.0;
  BOOL made = NO;
  if (isFilm)
    made = [self writePictureOfAsset: asset inFile: file toPath: tmpPath
                        keyframeOnly: YES];
  if (!made)
    made = [self writePictureOfAsset: asset inFile: file toPath: tmpPath
                        keyframeOnly: NO];

  NSFileManager *fm = [NSFileManager defaultManager];
  BOOL ok = made;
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

  [[VEThumbnailCache sharedCache].folderSize contentsDidChange];
  asset.thumbnailPath = targetPath;
  return YES;
}

@end
