/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEMediaAsset;

/* Persistent waveform cache for timeline rendering. Stores peak data in
 * ~/Library/Caches/VideoEdit/Waveforms/ using asset uniqueID as filename.
 * Implements LRU eviction when cache exceeds maxCacheSize (default 500MB). */
@interface VEWaveformCache : NSObject

+ (instancetype)sharedCache;

+ (NSString *)cacheDirectory;

- (void)clearCache;

- (NSData *)waveformDataForAsset:(VEMediaAsset *)asset;

- (void)cacheWaveformData:(NSData *)data forAsset:(VEMediaAsset *)asset;

- (unsigned long long)cacheSize;

@property (nonatomic, assign) unsigned long long maxCacheSize;

@end