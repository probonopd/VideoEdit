/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEMediaAsset.h"

typedef NS_ENUM(NSInteger, VEProxyMode)
{
  VEProxyModeAutomatic = 0,
  VEProxyModeNever = 1,
  VEProxyModeAsk = 2
};

extern NSString * const VEProxyManagerErrorDomain;

typedef NS_ENUM(NSInteger, VEProxyManagerError)
{
  VEProxyManagerErrorFFmpegNotFound = 1,
  VEProxyManagerErrorGenerationFailed = 2,
  VEProxyManagerErrorCancelled = 3
};

@class VEProxyGenerator;

@interface VEProxyManager : NSObject

+ (instancetype)sharedManager;

@property (nonatomic, readonly) NSString *proxyCacheDirectory;

- (NSString *)proxyPathForAsset:(VEMediaAsset *)asset;
- (BOOL)hasProxyForAsset:(VEMediaAsset *)asset;
- (void)generateProxyForAsset:(VEMediaAsset *)asset
                   completion:(void (^)(BOOL success, NSError *error))completion;
- (void)removeProxyForAsset:(VEMediaAsset *)asset;
- (void)removeAllProxies;
- (void)cancelGenerationForAsset:(VEMediaAsset *)asset;

@end
