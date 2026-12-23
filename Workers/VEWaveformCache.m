/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEWaveformCache.h"
#import "VEMediaAsset.h"
#import "VEWaveformStore.h"
#include <unistd.h>

static const unsigned long long kDefaultMaxCacheSize = 500 * 1024 * 1024;

@interface VEWaveformCache ()
@property (nonatomic, strong) NSCache *memoryCache;
@end

/* Used by the import's worker threads and the views at once: NSCache
 * takes that, a dictionary of access times that nothing read did not. */
@implementation VEWaveformCache
{
  NSUInteger _writesSinceEviction;
}

+ (instancetype)sharedCache
{
  static VEWaveformCache *cache = nil;
  @synchronized (self)
    {
      if (!cache)
        cache = [[VEWaveformCache alloc] init];
    }
  return cache;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _memoryCache = [[NSCache alloc] init];
      _memoryCache.countLimit = 200;
      _maxCacheSize = kDefaultMaxCacheSize;
      _folderSize = [[VEFolderSize alloc] initWithFolder: ^{
        return [VEWaveformCache cacheDirectory];
      }];
    }
  return self;
}

/* Shares the store's base so every per-asset cache lives under one root
 * that tests can redirect to a scratch directory.  Not the store's own
 * "Waveforms" kind: eviction and clearing empty the whole directory and
 * would take the store's .vepeak files with them. */
+ (NSString *)cacheDirectory
{
  return [VEWaveformStore cacheDirectoryForKind: @"WaveformCache"];
}

- (NSString *)cachePathForAssetID:(NSString *)assetID
{
  if (!assetID)
    return nil;
  NSString *dir = [[self class] cacheDirectory];
  if (!dir)
    return nil;
  return [dir stringByAppendingPathComponent: assetID];
}

- (NSData *)waveformDataForAsset:(VEMediaAsset *)asset
{
  if (!asset || !asset.uniqueID)
    return nil;

  NSString *assetID = asset.uniqueID;

  NSData *memoryCached = [_memoryCache objectForKey: assetID];
  if (memoryCached)
    return memoryCached;

  NSString *path = [self cachePathForAssetID: assetID];
  if (!path)
    return nil;

  NSFileManager *fm = [NSFileManager defaultManager];
  if (![fm fileExistsAtPath: path])
    return nil;

  NSData *data = [NSData dataWithContentsOfFile: path];
  if (!data)
    return nil;

  [_memoryCache setObject: data forKey: assetID];

  return data;
}

- (void)cacheWaveformData:(NSData *)data forAsset:(VEMediaAsset *)asset
{
  if (!data || !asset || !asset.uniqueID)
    return;

  NSString *assetID = asset.uniqueID;
  NSString *path = [self cachePathForAssetID: assetID];
  if (!path)
    return;

  NSString *tmpPath = [path stringByAppendingFormat: @".%d.tmp", (int)getpid()];
  if (![data writeToFile: tmpPath atomically: YES])
    return;

  NSFileManager *fm = [NSFileManager defaultManager];
  [fm removeItemAtPath: path error: nil];
  if (![fm moveItemAtPath: tmpPath toPath: path error: nil])
    {
      [fm removeItemAtPath: tmpPath error: nil];
      return;
    }

  [_memoryCache setObject: data forKey: assetID];
  [_folderSize contentsDidChange];

  /* Measuring the folder reads the size of every file in it; with the
   * waveforms of some thousand files that costs more than making one.
   * Files are small, so looking now and then keeps the limit. */
  BOOL look;
  @synchronized (self)
    {
      look = _writesSinceEviction++ % 64 == 0;
    }
  if (look)
    [self evictIfNeeded];
}

- (unsigned long long)cacheSize
{
  NSString *dir = [[self class] cacheDirectory];
  if (!dir)
    return 0;

  NSFileManager *fm = [NSFileManager defaultManager];
  NSDirectoryEnumerator *enumerator = [fm enumeratorAtPath: dir];
  unsigned long long total = 0;
  NSString *file;
  while ((file = [enumerator nextObject]))
    {
      NSString *fullPath = [dir stringByAppendingPathComponent: file];
      NSDictionary *attrs = [fm attributesOfItemAtPath: fullPath error: nil];
      total += [attrs fileSize];
    }
  return total;
}

- (void)evictIfNeeded
{
  if ([self cacheSize] <= _maxCacheSize)
    return;

  NSString *dir = [[self class] cacheDirectory];
  if (!dir)
    return;

  NSFileManager *fm = [NSFileManager defaultManager];
  NSDirectoryEnumerator *enumerator = [fm enumeratorAtPath: dir];

  NSMutableArray *files = [NSMutableArray array];
  NSString *file;
  while ((file = [enumerator nextObject]))
    {
      NSString *fullPath = [dir stringByAppendingPathComponent: file];
      NSDictionary *attrs = [fm attributesOfItemAtPath: fullPath error: nil];
      NSDate *modDate = attrs[NSFileModificationDate];
      if (modDate)
        [files addObject: @{
          @"path": fullPath,
          @"date": modDate,
          @"size": attrs[NSFileSize] ?: @(0)
        }];
    }

  [files sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
    return [a[@"date"] compare: b[@"date"]];
  }];

  unsigned long long targetSize = _maxCacheSize * 8 / 10;
  for (NSDictionary *entry in files)
    {
      if ([self cacheSize] <= targetSize)
        break;
      [fm removeItemAtPath: entry[@"path"] error: nil];
      NSString *assetID = [[entry[@"path"] lastPathComponent] copy];
      [_memoryCache removeObjectForKey: assetID];
      [assetID release];
    }
}

- (void)clearCache
{
  NSString *dir = [[self class] cacheDirectory];
  if (!dir)
    return;

  NSFileManager *fm = [NSFileManager defaultManager];
  NSDirectoryEnumerator *enumerator = [fm enumeratorAtPath: dir];
  NSString *file;
  while ((file = [enumerator nextObject]))
    {
      NSString *fullPath = [dir stringByAppendingPathComponent: file];
      [fm removeItemAtPath: fullPath error: nil];
    }

  [_memoryCache removeAllObjects];
  [_folderSize setEmpty];
}

@end