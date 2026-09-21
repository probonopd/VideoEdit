/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProxyManager.h"
#import "VEProxyGenerator.h"
#import "VEWaveformStore.h"
#import <sys/stat.h>

NSString * const VEProxyManagerErrorDomain = @"VEProxyManagerErrorDomain";

@interface VEProxyManager ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, VEProxyGenerator *> *activeGenerators;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *proxyPathCache;
@property (nonatomic, strong) NSString *cachedProxyDirectory;
@end

@implementation VEProxyManager

+ (instancetype)sharedManager
{
  static VEProxyManager *instance = nil;
  @synchronized(self)
    {
      if (instance == nil)
        instance = [[self alloc] init];
    }
  return instance;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _activeGenerators = [[NSMutableDictionary alloc] init];
      _proxyPathCache = [[NSMutableDictionary alloc] init];
    }
  return self;
}

- (NSString *)proxyCacheDirectory
{
  if (_cachedProxyDirectory != nil)
    return _cachedProxyDirectory;

  NSString *base = [VEWaveformStore cacheBaseDirectory];
  if (base == nil)
    base = @"/tmp";

  _cachedProxyDirectory =
    [[base stringByAppendingPathComponent: @"Proxies"]
         stringByAppendingPathComponent:
           [NSString stringWithFormat: @"VideoEdit-Proxies-%ld",
                 (long) getuid()]];

  NSFileManager *fm = [NSFileManager defaultManager];
  if (![fm fileExistsAtPath: _cachedProxyDirectory])
    {
      [fm createDirectoryAtPath: _cachedProxyDirectory
     withIntermediateDirectories: YES
                      attributes: nil
                           error: nil];
    }
  return _cachedProxyDirectory;
}

- (NSString *)proxyPathForAsset:(VEMediaAsset *)asset
{
  if (asset == nil || asset.uniqueID == nil)
    return nil;

  NSString *cached = _proxyPathCache[asset.uniqueID];
  if (cached != nil)
    return cached;

  NSString *proxyPath =
    [[self proxyCacheDirectory]
         stringByAppendingPathComponent:
           [NSString stringWithFormat: @"%@.mp4", asset.uniqueID]];

  if ([[NSFileManager defaultManager] fileExistsAtPath: proxyPath])
    {
      _proxyPathCache[asset.uniqueID] = proxyPath;
      return proxyPath;
    }
  return nil;
}

- (BOOL)hasProxyForAsset:(VEMediaAsset *)asset
{
  return [self proxyPathForAsset: asset] != nil;
}

- (void)generateProxyForAsset:(VEMediaAsset *)asset
                   completion:(void (^)(BOOL success, NSError *error))completion
{
  if (asset == nil || asset.uniqueID == nil)
    {
      if (completion)
        {
          NSError *error =
            [NSError errorWithDomain: VEProxyManagerErrorDomain
                                code: VEProxyManagerErrorGenerationFailed
                            userInfo: @{ NSLocalizedDescriptionKey:
                                           _(@"Asset is nil or has no ID.") }];
          completion(NO, error);
        }
      return;
    }

  if ([self hasProxyForAsset: asset])
    {
      if (completion)
        completion(YES, nil);
      return;
    }

  if (_activeGenerators[asset.uniqueID] != nil)
    {
      if (completion)
        completion(YES, nil);
      return;
    }

  VEProxyGenerator *generator =
    [[VEProxyGenerator alloc] initWithAsset: asset
                                proxyPath: [self proxyPathForAsset: asset]
                      proxyCacheDirectory: [self proxyCacheDirectory]];

  _activeGenerators[asset.uniqueID] = generator;

  [generator generateWithCompletion: ^(BOOL success, NSError *error) {
    [self->_activeGenerators removeObjectForKey: asset.uniqueID];

    if (success)
      self->_proxyPathCache[asset.uniqueID] = generator.proxyPath;

    if (completion)
      completion(success, error);
  }];
}

- (void)removeProxyForAsset:(VEMediaAsset *)asset
{
  if (asset == nil || asset.uniqueID == nil)
    return;

  VEProxyGenerator *gen = _activeGenerators[asset.uniqueID];
  if (gen != nil)
    {
      [gen cancel];
      [_activeGenerators removeObjectForKey: asset.uniqueID];
    }

  NSString *proxyPath = _proxyPathCache[asset.uniqueID];
  if (proxyPath == nil)
    {
      proxyPath =
        [[self proxyCacheDirectory]
             stringByAppendingPathComponent:
               [NSString stringWithFormat: @"%@.mp4", asset.uniqueID]];
    }

  if (proxyPath != nil)
    [[NSFileManager defaultManager] removeItemAtPath: proxyPath error: nil];

  [_proxyPathCache removeObjectForKey: asset.uniqueID];
}

- (void)removeAllProxies
{
  for (NSString *assetID in _activeGenerators.allKeys)
    {
      VEProxyGenerator *gen = _activeGenerators[assetID];
      [gen cancel];
    }
  [_activeGenerators removeAllObjects];

  NSString *dir = [self proxyCacheDirectory];
  NSFileManager *fm = [NSFileManager defaultManager];
  for (NSString *file in [fm contentsOfDirectoryAtPath: dir error: nil])
    {
      if ([file.pathExtension isEqualToString: @"mp4"])
        [fm removeItemAtPath: [dir stringByAppendingPathComponent: file]
                       error: nil];
    }
  [_proxyPathCache removeAllObjects];
}

- (void)cancelGenerationForAsset:(VEMediaAsset *)asset
{
  if (asset == nil || asset.uniqueID == nil)
    return;

  VEProxyGenerator *gen = _activeGenerators[asset.uniqueID];
  if (gen != nil)
    {
      [gen cancel];
      [_activeGenerators removeObjectForKey: asset.uniqueID];
    }
}

@end
