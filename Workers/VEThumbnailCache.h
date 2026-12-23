/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

@class VEMediaAsset;
@class VEFolderSize;

/* Persistent thumbnail cache for the media browser. Stores PNG thumbnails
 * in ~/Library/Caches/VideoEdit/Thumbnails/ using asset uniqueID as filename.
 * Implements LRU eviction when cache exceeds maxCacheSize (default 500MB). */
@interface VEThumbnailCache : NSObject

+ (instancetype)sharedCache;

+ (NSString *)cacheDirectory;

- (void)clearCache;

- (NSImage *)thumbnailForAsset:(VEMediaAsset *)asset size:(NSSize)size;

- (void)saveThumbnail:(NSImage *)image forAsset:(VEMediaAsset *)asset;

/* Counts every file, each time. */
@property (nonatomic, readonly) unsigned long long cacheSize;

/* The same for showing it: kept, and counted in the background. */
@property (nonatomic, readonly) VEFolderSize *folderSize;
@property (nonatomic, assign) unsigned long long maxCacheSize;

@end
