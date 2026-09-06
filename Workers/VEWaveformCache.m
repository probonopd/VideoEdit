/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEWaveformCache.h"
#import "VEMediaAsset.h"

static const unsigned long long kDefaultMaxCacheSize = 500 * 1024 * 1024;

@interface VEWaveformCache ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDate *> *accessTimes;
@property (nonatomic, strong) NSCache *memoryCache;
@end

@implementation VEWaveformCache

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
      _accessTimes = [[NSMutableDictionary alloc] init];
      _memoryCache = [[NSCache alloc] init];
      _memoryCache.countLimit = 200;
      _maxCacheSize = kDefaultMaxCacheSize;
      [self ensureCacheDirectoryExists];
    }
  return self;
}

+ (NSString *)cacheDirectory
{
  NSArray *cacheDirs = NSSearchPathForDirectoriesInDomains(
      NSCachesDirectory, NSUserDomainMask, YES);
  NSString *cacheDir = cacheDirs.firstObject;
  if (!cacheDir)
    return nil;
  NSString *dir = [[cacheDir stringByAppendingPathComponent: @"VideoEdit"]
                   stringByAppendingPathComponent: @"Waveforms"];
  return dir;
}

- (void)ensureCacheDirectoryExists
{
  NSString *dir = [[self class] cacheDirectory];
  if (!dir)
    return;
  [[NSFileManager defaultManager] createDirectoryAtPath: dir
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: nil];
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
    {
      _accessTimes[assetID] = [NSDate date];
      return memoryCached;
    }

  NSString *path = [self cachePathForAssetID: assetID];
  if (!path)
    return nil;

  NSFileManager *fm = [NSFileManager defaultManager];
  if (![fm fileExistsAtPath: path])
    return nil;

  NSData *data = [NSData dataWithContentsOfFile: path];
  if (!data)
    return nil;

  _accessTimes[assetID] = [NSDate date];
  [_memoryCache setObject: data forKey: assetID];

  return data;
}

- (void)cacheWaveformData:(NSData *)data forAsset:(VEMediaAsset *)asset
{
  if (!data || !asset || !asset.uniqueID)
    return;

  [self ensureCacheDirectoryExists];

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

  _accessTimes[assetID] = [NSDate date];
  [_memoryCache setObject: data forKey: assetID];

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
      [_accessTimes removeObjectForKey: assetID];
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

  [_accessTimes removeAllObjects];
  [_memoryCache removeAllObjects];
}

@end