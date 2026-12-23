/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEImportQueue.h"
#import "NSString+VEOrder.h"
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

NSString * const VEImportQueueDidReadSoundNotification =
  @"VEImportQueueDidReadSoundNotification";
NSString * const VEImportQueueAssetKey = @"asset";

@implementation VEImportQueue
{
  /* The batch being read is the first one. One after the other keeps
   * the order of the files simple to reason about; within a batch several
   * files are read at once. Main thread only. */
  NSMutableArray<VEImportBatch *> *_batches;
  VEWorkGang *_gang;
  /* Files of finished batches, for "3 of 12" across all that wait. */
  NSInteger _finishedCount;

  /* Assets whose sound is still to be read, and how many threads are at
   * it. Both behind the lock. */
  NSLock *_soundLock;
  NSMutableArray<VEMediaAsset *> *_soundWaiting;
  NSUInteger _soundThreads;
  /* Assets handed over whose notification has not gone out. Main thread
   * only. */
  NSUInteger _soundOwed;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _batches = [[NSMutableArray alloc] init];
      _soundLock = [NSLock new];
      _soundWaiting = [[NSMutableArray alloc] init];
    }
  return self;
}

- (void)dealloc
{
  [_gang release];
  [_batches release];
  [_soundLock release];
  [_soundWaiting release];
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
      [inside sortUsingSelector: @selector(ve_compareAsName:)];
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
  /* The batch being read ends after the files it is at. */
  [_gang cancel];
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
  NSUInteger count = [urls count];
  /* What became of each file, in the order of the files: its asset or the
   * reason why there is none. Written by the threads, each its own. */
  NSMutableArray *outcomes = [NSMutableArray arrayWithCapacity: count];
  for (NSUInteger i = 0; i < count; i++)
    [outcomes addObject: [NSNull null]];
  NSLock *lock = [[NSLock new] autorelease];
  __block NSInteger done = 0;

  _gang = [[VEWorkGang alloc]
    initWithItemCount: count
              workers: [VEWorkGang workerCount]
                 work: ^(NSUInteger index)
    {
      NSURL *url = urls[index];
      [self performSelectorOnMainThread: @selector(deliverStart:)
                             withObject: @[ url, @(index + 1) ]
                          waitUntilDone: NO];
      /* A failure is recorded and the batch moves on (SPEC 7). */
      NSError *error = nil;
      VEMediaAsset *asset = [self readFile: url error: &error];
      [lock lock];
      if (asset != nil)
        outcomes[index] = asset;
      else if (error != nil)
        outcomes[index] = error;
      NSInteger finished = ++done;
      [lock unlock];
      [self performSelectorOnMainThread: @selector(deliverProgress:)
                             withObject: @(finished)
                          waitUntilDone: NO];
    }
                 done: ^
    {
      NSMutableArray<VEMediaAsset *> *assets = [NSMutableArray array];
      NSMutableDictionary<NSURL *, NSError *> *errors =
        [NSMutableDictionary dictionary];
      for (NSUInteger i = 0; i < count; i++)
        {
          id outcome = outcomes[i];
          if ([outcome isKindOfClass: [VEMediaAsset class]])
            [assets addObject: outcome];
          else if ([outcome isKindOfClass: [NSError class]])
            errors[urls[i]] = outcome;
        }
      VEImportBatchResult *result =
        [[VEImportBatchResult new] autorelease];
      result.assets = assets;
      result.errors = errors;
      [self deliverBatchResult: result];
    }];
  [_gang start];
}

/* The finished asset with its preview, or nil. A preview that cannot be
 * made leaves the asset usable. The sound is read after the asset was
 * handed over: of a long recording that takes seconds, and nothing but
 * the waveform waits for it. Worker thread. */
- (VEMediaAsset *)readFile:(NSURL *)url error:(NSError **)error
{
  VEProbeWorker *probe = [[VEProbeWorker new] autorelease];
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = url;
  if (![probe probeAsset: asset error: error])
    return nil;
  if ([VEProbeWorker assetHasPicture: asset])
    [[[VEThumbnailer new] autorelease] generateThumbnailForAsset: asset
                                                           error: NULL];
  return asset;
}

#pragma mark - Sound

static BOOL HasSoundToRead(VEMediaAsset *asset)
{
  return asset.hasAudio && asset.mediaType != VEMediaTypeImage
    && asset.fileURL != nil && asset.uniqueID != nil;
}

/* Reads the peaks into both caches. NO when there is no sound to be had.
 * Worker thread. */
- (BOOL)readSoundOfAsset:(VEMediaAsset *)asset
               waveforms:(VEWaveformStore *)waveforms
{
  if (![waveforms generatePeaksForAsset: asset error: NULL])
    return NO;
  NSString *path = [waveforms peakFilePathForAssetID: asset.uniqueID];
  NSData *data = path != nil ? [NSData dataWithContentsOfFile: path] : nil;
  if (data == nil)
    return NO;
  [[VEWaveformCache sharedCache] cacheWaveformData: data forAsset: asset];
  return YES;
}

- (BOOL)isReadingSound
{
  return _soundOwed > 0;
}

- (void)readSoundOfAssets:(NSArray<VEMediaAsset *> *)assets
{
  NSMutableArray<VEMediaAsset *> *wanted = [NSMutableArray array];
  for (VEMediaAsset *asset in assets)
    if (HasSoundToRead(asset))
      [wanted addObject: asset];
  if ([wanted count] == 0)
    return;
  _soundOwed += [wanted count];

  /* Decoding sound is work for the processor, not waiting: two at once
   * at most, and one where there are only two cores, so that a film that
   * plays meanwhile keeps its own. */
  NSUInteger most =
    [[NSProcessInfo processInfo] activeProcessorCount] > 2 ? 2 : 1;
  NSUInteger starting = 0;
  [_soundLock lock];
  [_soundWaiting addObjectsFromArray: wanted];
  while (_soundThreads < most && _soundThreads < [_soundWaiting count])
    {
      _soundThreads++;
      starting++;
    }
  [_soundLock unlock];
  for (NSUInteger i = 0; i < starting; i++)
    [NSThread detachNewThreadSelector: @selector(readSoundOnThread)
                             toTarget: self
                           withObject: nil];
}

- (void)stopReadingSound
{
  [_soundLock lock];
  NSUInteger left = [_soundWaiting count];
  [_soundWaiting removeAllObjects];
  [_soundLock unlock];
  _soundOwed -= left;
}

- (void)readSoundOnThread
{
  signal(SIGPIPE, SIG_IGN);
  VEWaveformStore *waveforms = [[VEWaveformStore new] autorelease];
  waveforms.yieldsToOthers = YES;
  for (;;)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      [_soundLock lock];
      VEMediaAsset *asset = [[[_soundWaiting firstObject] retain]
                              autorelease];
      if (asset != nil)
        [_soundWaiting removeObjectAtIndex: 0];
      else
        _soundThreads--;
      [_soundLock unlock];
      if (asset != nil)
        {
          BOOL read = [self readSoundOfAsset: asset waveforms: waveforms];
          [self performSelectorOnMainThread: @selector(deliverSound:)
                                 withObject: @[ asset, @(read) ]
                              waitUntilDone: NO];
        }
      [pool release];
      if (asset == nil)
        break;
    }
}

/* Main thread only. */
- (void)deliverSound:(NSArray *)assetAndSuccess
{
  _soundOwed--;
  if ([assetAndSuccess[1] boolValue])
    [[NSNotificationCenter defaultCenter]
      postNotificationName: VEImportQueueDidReadSoundNotification
                    object: self
                  userInfo: @{ VEImportQueueAssetKey: assetAndSuccess[0] }];
}

#pragma mark - Opened projects

/* Makes what an asset of an opened project has no preview or waveform for.
 * Worker thread. */
- (void)prepareAsset:(VEMediaAsset *)asset
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *file = [asset.fileURL path];
  NSString *picture = asset.thumbnailPath;
  if (file == nil || ![fm fileExistsAtPath: file])
    return;
  if ([VEProbeWorker assetHasPicture: asset]
      && (picture == nil || ![fm fileExistsAtPath: picture]))
    [[[VEThumbnailer new] autorelease] generateThumbnailForAsset: asset
                                                           error: NULL];

  if (!HasSoundToRead(asset)
      || [[VEWaveformCache sharedCache] waveformDataForAsset: asset] != nil)
    return;
  [self readSoundOfAsset: asset
               waveforms: [[VEWaveformStore new] autorelease]];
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

  NSArray<VEMediaAsset *> *work = [[assets copy] autorelease];
  __block VEWorkGang *gang = [[VEWorkGang alloc]
    initWithItemCount: [work count]
              workers: [VEWorkGang workerCount]
                 work: ^(NSUInteger index)
    {
      [self prepareAsset: work[index]];
    }
                 done: ^
    {
      if (completion)
        completion(work);
      [gang release];
    }];
  [gang start];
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
  /* The gang's blocks hold the queue. */
  [_gang release];
  _gang = nil;
  if ([_batches count] > 0)
    {
      _finishedCount += [batch.urls count];
      [self startNextBatch];
    }
  else
    _finishedCount = 0;
  if (batch.completion)
    batch.completion(result.assets, result.errors);
  [self readSoundOfAssets: result.assets];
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
