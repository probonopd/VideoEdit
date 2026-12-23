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

- (void)dealloc
{
  [_assets release];
  [_errors release];
  [super dealloc];
}

@end

/* Files handed over in one go, with who wants to hear about them. */
@interface VEImportBatch : NSObject
@property (nonatomic, copy) NSArray<NSURL *> *urls;
@property (nonatomic, copy) void (^completion)(NSArray<VEMediaAsset *> *,
  NSDictionary<NSURL *, NSError *> *);
@end

@implementation VEImportBatch

- (void)dealloc
{
  [_urls release];
  [_completion release];
  [super dealloc];
}

@end

@implementation VEImportQueue
{
  /* The batch being read is the first one. One after the other keeps
   * cache writes and the order of the files simple to reason about.
   * Main thread only. */
  NSMutableArray<VEImportBatch *> *_batches;
  VEBackgroundTask *_task;
  /* Files of finished batches, for "3 of 12" across all that wait. */
  NSInteger _finishedCount;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    _batches = [[NSMutableArray alloc] init];
  return self;
}

- (void)dealloc
{
  [_task release];
  [_batches release];
  [_progressHandler release];
  [_startHandler release];
  [super dealloc];
}

+ (NSArray<NSString *> *)importableFileTypes
{
  static NSArray<NSString *> *types = nil;
  if (types == nil)
    {
      NSArray<NSString *> *extensions =
        @[ @"mp4", @"mov", @"avi", @"mkv", @"m4v", @"webm", @"ts", @"mts",
           @"m2ts", @"mpg", @"mpeg", @"vob", @"wmv", @"flv", @"3gp", @"3g2",
           @"ogv", @"mxf", @"dv",
           @"mp3", @"wav", @"m4a", @"flac", @"ogg", @"oga", @"opus", @"aac",
           @"ac3", @"aiff", @"aif", @"wma", @"mka", @"amr", @"caf",
           @"png", @"jpg", @"jpeg", @"tiff", @"tif", @"bmp", @"gif",
           @"heic", @"heif", @"avif", @"webp" ];
      NSMutableArray<NSString *> *all = [NSMutableArray arrayWithArray:
        @[ @"public.movie", @"public.audio", @"public.image" ]];
      /* The open panel compares letter by letter, and cameras and phones
       * write IMG_0001.MOV. */
      for (NSString *extension in extensions)
        {
          [all addObject: extension];
          [all addObject: [extension uppercaseString]];
          [all addObject: [extension capitalizedString]];
        }
      types = [all copy];
    }
  return types;
}

+ (BOOL)isUserFolder:(NSString *)path
{
  NSString *folder = [path stringByStandardizingPath];
  if ([[folder lastPathComponent] hasPrefix: @"."])
    return NO;
  NSMutableArray<NSString *> *others = [NSMutableArray arrayWithArray:
    NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,
                                        NSAllDomainsMask, YES)];
  [others addObject: [NSHomeDirectory()
                       stringByAppendingPathComponent: @"Library"]];
  [others addObject: [VEWaveformStore cacheBaseDirectory]];
  for (NSString *other in others)
    if ([folder isEqualToString: [other stringByStandardizingPath]])
      return NO;
  return YES;
}

+ (NSArray<NSString *> *)filesInFolder:(NSString *)folder
{
  NSMutableArray<NSString *> *files = [NSMutableArray array];
  NSDirectoryEnumerator *enumerator =
    [[NSFileManager defaultManager] enumeratorAtPath: folder];
  NSString *entry;
  for (;;)
    {
      /* A home folder has a great many entries. */
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      entry = [enumerator nextObject];
      if (entry != nil)
        {
          BOOL isFolder = [[[enumerator fileAttributes] fileType]
                            isEqualToString: NSFileTypeDirectory];
          if (isFolder)
            {
              if (![self isUserFolder:
                      [folder stringByAppendingPathComponent: entry]])
                [enumerator skipDescendents];
            }
          /* Hidden files are the "._" companions some cards carry. */
          else if (![[entry lastPathComponent] hasPrefix: @"."])
            [files addObject: entry];
        }
      BOOL atEnd = entry == nil;
      [pool release];
      if (atEnd)
        break;
    }
  return files;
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
      for (NSString *entry in [self filesInFolder: path])
        if ([extensions containsObject:
               [[entry pathExtension] lowercaseString]])
          [inside addObject: entry];
      [inside sortUsingSelector: @selector(localizedStandardCompare:)];
      for (NSString *entry in inside)
        [found addObject: [NSURL fileURLWithPath:
          [path stringByAppendingPathComponent: entry]]];
    }
  return found;
}

- (BOOL)isImporting
{
  return [_batches count] > 0;
}

- (void)importFiles:(NSArray<NSURL *> *)urls
  completionHandler:(void (^)(NSArray<VEMediaAsset *> *,
                              NSDictionary<NSURL *, NSError *> *))completion
{
  if ([urls count] == 0)
    {
      if (completion)
        completion(@[], @{});
      return;
    }

  VEImportBatch *batch = [[VEImportBatch alloc] init];
  batch.urls = urls;
  batch.completion = completion;
  [_batches addObject: batch];
  [batch release];
  if ([_batches count] == 1)
    [self startNextBatch];
}

- (void)stopImporting
{
  if ([_batches count] == 0)
    return;
  /* The batch being read ends after the file it is at. */
  [_task cancel];
  NSArray<VEImportBatch *> *waiting =
    [_batches subarrayWithRange: NSMakeRange(1, [_batches count] - 1)];
  [_batches removeObjectsInArray: waiting];
  for (VEImportBatch *batch in waiting)
    if (batch.completion)
      batch.completion(@[], @{});
}

- (NSInteger)totalCount
{
  NSInteger total = _finishedCount;
  for (VEImportBatch *batch in _batches)
    total += [batch.urls count];
  return total;
}

- (void)startNextBatch
{
  NSArray<NSURL *> *urls = [_batches[0] urls];
  _task = [VEBackgroundTask taskWithWorkBlock:
         ^(VEBackgroundTask *running)
         {
           signal(SIGPIPE, SIG_IGN);
           NSMutableArray<VEMediaAsset *> *assets = [NSMutableArray array];
           NSMutableDictionary<NSURL *, NSError *> *errors =
             [NSMutableDictionary dictionary];
           NSInteger done = 0;

           /* A failure is recorded and the batch moves on (SPEC 7). */
           for (NSURL *url in urls)
             {
               if ([running isCancelled])
                 break;
               NSAutoreleasePool *pool = [NSAutoreleasePool new];
               [self performSelectorOnMainThread: @selector(deliverStart:)
                                      withObject: @[ url, @(done + 1) ]
                                   waitUntilDone: YES];
               NSError *error = nil;
               VEMediaAsset *asset = [self readFile: url error: &error];
               if (asset != nil)
                 [assets addObject: asset];
               else
                 errors[url] = error;
               done++;
               [self performSelectorOnMainThread: @selector(deliverProgress:)
                                      withObject: @(done)
                                   waitUntilDone: YES];
               [pool release];
             }

           VEImportBatchResult *result = [VEImportBatchResult new];
           result.assets = assets;
           result.errors = errors;
           [self performSelectorOnMainThread: @selector(deliverBatchResult:)
                                  withObject: result
                               waitUntilDone: YES];
           [result release];
         }];
  [_task start];
}

/* The finished asset with its preview and its waveform, or nil. A preview
 * that cannot be made leaves the asset usable. Worker thread. */
- (VEMediaAsset *)readFile:(NSURL *)url error:(NSError **)error
{
  VEProbeWorker *probe = [[VEProbeWorker new] autorelease];
  VEThumbnailer *thumbnailer = [[VEThumbnailer new] autorelease];
  VEWaveformStore *waveforms = [[VEWaveformStore new] autorelease];

  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = url;
  if (![probe probeAsset: asset error: error])
    return nil;

  [thumbnailer generateThumbnailForAsset: asset error: NULL];
  if (asset.hasAudio && asset.mediaType != VEMediaTypeImage
      && [waveforms generatePeaksForAsset: asset error: NULL])
    {
      NSData *data = [NSData dataWithContentsOfFile:
        [waveforms peakFilePathForAssetID: asset.uniqueID]];
      if (data != nil)
        [[VEWaveformCache sharedCache] cacheWaveformData: data
                                                forAsset: asset];
    }
  return asset;
}

/* Makes what an asset of an opened project has no preview or waveform for.
 * Worker thread. */
- (void)prepareAsset:(VEMediaAsset *)asset
         thumbnailer:(VEThumbnailer *)thumbnailer
           waveforms:(VEWaveformStore *)waveforms
{
  NSFileManager *fm = [NSFileManager defaultManager];
  if (asset.fileURL == nil || ![fm fileExistsAtPath: [asset.fileURL path]])
    return;
  if (asset.thumbnailPath == nil
      || ![fm fileExistsAtPath: asset.thumbnailPath])
    [thumbnailer generateThumbnailForAsset: asset error: NULL];

  if (!asset.hasAudio || asset.mediaType == VEMediaTypeImage
      || [[VEWaveformCache sharedCache] waveformDataForAsset: asset] != nil
      || ![waveforms generatePeaksForAsset: asset error: NULL])
    return;
  NSString *path = [waveforms peakFilePathForAssetID: asset.uniqueID];
  NSData *data = path != nil ? [NSData dataWithContentsOfFile: path] : nil;
  if (data != nil)
    [[VEWaveformCache sharedCache] cacheWaveformData: data forAsset: asset];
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

           for (VEMediaAsset *asset in work)
             {
               if ([running isCancelled])
                 break;
               /* Every file goes through two helpers, whose pipes are only
                * closed with the pool. */
               NSAutoreleasePool *pool = [NSAutoreleasePool new];
               [self prepareAsset: asset thumbnailer: thumbnailer
                        waveforms: waveforms];
               [pool release];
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
- (void)deliverStart:(NSArray *)urlAndNumber
{
  if (_startHandler)
    _startHandler(urlAndNumber[0],
                  _finishedCount + [urlAndNumber[1] integerValue],
                  [self totalCount]);
}

/* Main thread only. */
- (void)deliverProgress:(NSNumber *)done
{
  if (_progressHandler)
    _progressHandler(_finishedCount + [done integerValue],
                     [self totalCount]);
}

/* Main thread only. */
- (void)deliverBatchResult:(VEImportBatchResult *)result
{
  VEImportBatch *batch = [[_batches[0] retain] autorelease];
  [_batches removeObjectAtIndex: 0];
  /* The task's work block holds the queue. */
  [_task release];
  _task = nil;
  if ([_batches count] > 0)
    {
      _finishedCount += [batch.urls count];
      [self startNextBatch];
    }
  else
    _finishedCount = 0;
  if (batch.completion)
    batch.completion(result.assets, result.errors);
}

+ (NSString *)droppedMediaDirectory
{
  return [VEWaveformStore cacheDirectoryForKind: @"Dropped Media"];
}

- (void)importData:(NSData *)data
      withExtension:(NSString *)extension
  completionHandler:(void (^)(NSArray<VEMediaAsset *> *,
                              NSDictionary<NSURL *, NSError *> *))completion
{
  if ([data length] == 0)
    {
      if (completion)
        completion(@[], @{});
      return;
    }

  NSString *directory = [VEImportQueue droppedMediaDirectory];
  NSString *path = nil;
  int number = 1;
  do
    path = [directory stringByAppendingPathComponent:
      [NSString stringWithFormat: @"%@ %d.%@", _(@"Picture"), number++,
                                  extension]];
  while ([[NSFileManager defaultManager] fileExistsAtPath: path]);

  NSURL *url = [NSURL fileURLWithPath: path];
  if (![data writeToFile: path atomically: YES])
    {
      NSError *error = [NSError errorWithDomain: VEImportErrorDomain
                                           code: VEImportErrorProbeFailed
                                       userInfo:
        @{ NSLocalizedDescriptionKey:
             _(@"There is no room to keep it, or the folder for it cannot "
               @"be written to.") }];
      if (completion)
        completion(@[], @{ url: error });
      return;
    }

  [self importFiles: @[ url ] completionHandler: completion];
}

@end
