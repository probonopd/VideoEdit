/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEImportQueue.h"
#import "VEBackgroundTask.h"
#import "VEProbeWorker.h"
#import "VEThumbnailer.h"
#import "VEWaveformStore.h"
#import "VEWaveformCache.h"

/* Payload for hopping back to the main thread with two values through the
 * single-object performSelector API. */
@interface VEImportBatchResult : NSObject
@property (nonatomic, copy) NSArray<VEMediaAsset *> *assets;
@property (nonatomic, copy) NSDictionary<NSURL *, NSError *> *errors;
@end

@implementation VEImportBatchResult
@end

@implementation VEImportQueue
{
  /* Set while a batch runs so overlapping imports are refused instead of
   * interleaved; serial processing keeps cache writes and FIFO order
   * simple to reason about. */
  BOOL _busy;
  /* The batch's completion handler; captured here because it must run on
   * the main thread while importFiles: returns immediately. */
  void (^_completionBlock)(NSArray<VEMediaAsset *> *,
                           NSDictionary<NSURL *, NSError *> *);
}

+ (NSArray<NSString *> *)importableFileTypes
{
  return @[ @"public.movie", @"public.audio", @"public.image",
            @"mp4", @"mov", @"avi", @"mkv", @"m4v", @"webm", @"ts",
            @"mts", @"mpg", @"mpeg", @"wmv", @"flv",
            @"mp3", @"wav", @"m4a", @"flac", @"ogg", @"aac", @"aiff",
            @"png", @"jpg", @"jpeg", @"tiff", @"tif", @"bmp", @"gif",
            @"heic", @"webp" ];
}

+ (NSArray<NSURL *> *)mediaFilesInURLs:(NSArray<NSURL *> *)urls
{
  NSFileManager *fileManager = [NSFileManager defaultManager];
  NSSet<NSString *> *extensions =
    [NSSet setWithArray: [self importableFileTypes]];
  NSMutableArray<NSURL *> *found = [NSMutableArray array];

  for (NSURL *url in urls)
    {
      NSString *path = [url path];
      BOOL isDirectory = NO;
      if (![fileManager fileExistsAtPath: path isDirectory: &isDirectory])
        continue;
      if (!isDirectory)
        {
          [found addObject: url];
          continue;
        }

      /* Sorted, so a folder of takes arrives in the order it is read in
       * the file manager rather than in whatever order the disk gives. */
      NSMutableArray<NSString *> *inside = [NSMutableArray array];
      for (NSString *entry in [fileManager enumeratorAtPath: path])
        {
          NSString *extension = [[entry pathExtension] lowercaseString];
          if ([extension length] == 0
              || ![extensions containsObject: extension])
            continue;
          [inside addObject: entry];
        }
      [inside sortUsingSelector: @selector(localizedStandardCompare:)];
      for (NSString *entry in inside)
        [found addObject: [NSURL fileURLWithPath:
          [path stringByAppendingPathComponent: entry]]];
    }
  return found;
}

- (void)importFiles:(NSArray<NSURL *> *)urls
  completionHandler:(void (^)(NSArray<VEMediaAsset *> *,
                              NSDictionary<NSURL *, NSError *> *))completion
{
  if (!completion || urls.count == 0)
    {
      completion(@[], @{});
      return;
    }

  @synchronized (self)
    {
      if (_busy)
        {
          completion(@[], @{});
          return;
        }
      _busy = YES;
    }

  _completionBlock = [completion copy];

  NSMutableArray<NSURL *> *queue = [urls mutableCopy];
  NSMutableArray<VEMediaAsset *> *assets = [NSMutableArray array];
  NSMutableDictionary<NSURL *, NSError *> *errors =
    [NSMutableDictionary dictionary];
  NSInteger totalCount = urls.count;

  VEBackgroundTask *task =
    [VEBackgroundTask taskWithWorkBlock:
         ^(VEBackgroundTask *running)
         {
           signal(SIGPIPE, SIG_IGN);
           VEProbeWorker *probe = [VEProbeWorker new];
           VEThumbnailer *thumbnailer = [VEThumbnailer new];
           VEWaveformStore *waveforms = [VEWaveformStore new];

            /* Serial FIFO: pop from the front until done. A failure is
             * recorded and the batch moves on (SPEC 7). */
            while (![running isCancelled])
              {
                NSURL *url = nil;
                @synchronized (self)
                  {
                    if (queue.count == 0)
                      break;
                    url = [[queue objectAtIndex: 0] retain];
                    [queue removeObjectAtIndex: 0];
                  }
                if (!url)
                  continue;

                VEMediaAsset *asset = [VEMediaAsset new];
                asset.fileURL = url;

                NSError *fileError = nil;
                if ([probe probeAsset: asset error: &fileError])
                  {
                    NSError *thumbError = nil;
                    [thumbnailer generateThumbnailForAsset: asset
                                                     error: &thumbError];

                    if (asset.hasAudio
                        && asset.mediaType != VEMediaTypeImage)
                      {
                        NSError *waveError = nil;
                        [waveforms generatePeaksForAsset: asset
                                                   error: &waveError];
                        if (!waveError)
                          {
                            NSString *path = [waveforms peakFilePathForAssetID: asset.uniqueID];
                            if (path)
                              {
                                NSData *data = [NSData dataWithContentsOfFile: path];
                                if (data)
                                  [[VEWaveformCache sharedCache] cacheWaveformData: data
                                                                         forAsset: asset];
                              }
                          }
                      }
                   @synchronized (self)
                     {
                       [assets addObject: asset];
                     }
                 }
               else
                 {
                   @synchronized (self)
                     {
                       errors[url] = fileError;
                     }
                 }

               if (self->_progressHandler)
                 {
                   NSInteger completed = totalCount - queue.count;
                   [self performSelectorOnMainThread:
                              @selector(deliverProgress:)
                              withObject:
                                @[ @(completed), @(totalCount) ]
                              waitUntilDone: YES];
                 }
               /* Released only here because a failed file is keyed by it. */
               [url release];
             }

           VEImportBatchResult *result = [VEImportBatchResult new];
           @synchronized (self)
             {
               result.assets = [assets copy];
               result.errors = [errors copy];
               self->_busy = NO;
             }
           [self performSelectorOnMainThread:
                      @selector(deliverBatchResult:)
                      withObject: result
                      waitUntilDone: YES];
         }];

  task.completionHandler = ^(VEBackgroundTask *finished){
    /* Nothing extra here; the work block delivers the real batch result
     * itself so errors and assets arrive together. */
  };
  [task start];
}

- (void)prepareAssets:(NSArray<VEMediaAsset *> *)assets
           completion:(void (^)(NSArray<VEMediaAsset *> *prepared))completion
{
  if ([assets count] == 0)
    {
      if (completion)
        completion(@[]);
      return;
    }

  NSArray<VEMediaAsset *> *work = [assets copy];
  void (^done)(NSArray<VEMediaAsset *> *) = [completion copy];

  VEBackgroundTask *task =
    [VEBackgroundTask taskWithWorkBlock:
         ^(VEBackgroundTask *running)
         {
           signal(SIGPIPE, SIG_IGN);
           VEThumbnailer *thumbnailer = [VEThumbnailer new];
           VEWaveformStore *waveforms = [VEWaveformStore new];
           NSFileManager *fm = [NSFileManager defaultManager];

           for (VEMediaAsset *asset in work)
             {
               if ([running isCancelled])
                 break;
               if (asset.fileURL == nil
                   || ![fm fileExistsAtPath: [asset.fileURL path]])
                 continue;

               BOOL hasThumbnail = asset.thumbnailPath != nil
                 && [fm fileExistsAtPath: asset.thumbnailPath];
               if (!hasThumbnail)
                 [thumbnailer generateThumbnailForAsset: asset error: NULL];

               if (asset.hasAudio && asset.mediaType != VEMediaTypeImage
                   && [[VEWaveformCache sharedCache]
                        waveformDataForAsset: asset] == nil)
                 {
                   if ([waveforms generatePeaksForAsset: asset error: NULL])
                     {
                       NSString *path =
                         [waveforms peakFilePathForAssetID: asset.uniqueID];
                       NSData *data = path != nil
                         ? [NSData dataWithContentsOfFile: path] : nil;
                       if (data != nil)
                         [[VEWaveformCache sharedCache]
                           cacheWaveformData: data forAsset: asset];
                     }
                 }
             }

           [thumbnailer release];
           [waveforms release];
           id payloadBlock = done != nil ? (id)done : (id)[NSNull null];
           [self performSelectorOnMainThread: @selector(deliverPrepared:)
                                  withObject: @[ work, payloadBlock ]
                               waitUntilDone: NO];
         }];
  [task start];
  [work release];
  [done release];
}

/* Main thread only. */
- (void)deliverPrepared:(NSArray *)payload
{
  NSArray<VEMediaAsset *> *prepared = payload[0];
  id block = payload[1];
  if (block != [NSNull null])
    ((void (^)(NSArray<VEMediaAsset *> *))block)(prepared);
}

/* Main thread only. */
- (void)deliverProgress:(NSArray *)numbers
{
  if (_progressHandler && numbers.count == 2)
    _progressHandler([numbers[0] integerValue], [numbers[1] integerValue]);
}

/* Main thread only. */
- (void)deliverBatchResult:(VEImportBatchResult *)result
{
  if (_completionBlock)
    _completionBlock(result.assets, result.errors);
}

- (void)importData:(NSData *)data
      withExtension:(NSString *)extension
  completionHandler:(void (^)(NSArray<VEMediaAsset *> *,
                              NSDictionary<NSURL *, NSError *> *))completion
{
  if (!completion || !data || data.length == 0)
    {
      completion(@[], @{});
      return;
    }

  NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
                        [NSString stringWithFormat: @"VideoEdit_import_%@.%@",
                          [[NSUUID UUID] UUIDString], extension]];
  if (![data writeToFile: tmpPath atomically: YES])
    {
      NSError *err = [NSError errorWithDomain: @"VEImportQueue"
                                         code: 1
                                     userInfo: @{ NSLocalizedDescriptionKey:
                                                  _(@"Failed to write temp file") }];
      completion(@[], @{ (id)[NSNull null]: err });
      return;
    }

  [self importFiles: @[ [NSURL fileURLWithPath: tmpPath] ]
      completionHandler: completion];
}

@end
