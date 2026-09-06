/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEMediaAsset;

/* Peaks per second; the timeline draws from this without knowing about
 * audio sample rates. */
extern const int kVEPeaksPerSecond;

/* Peak data cache for the timeline's audio waveform drawing. One file per
 * asset under the Waveforms cache directory, storing a normalized mono
 * peak envelope at kVEPeaksPerSecond values per second of media.
 *
 * The same helper also owns the on-disk layout of the whole import cache
 * (Thumbnails and Waveforms subdirectories) so both caches move together
 * in tests and preferences. */
@interface VEWaveformStore : NSObject

+ (NSString *)cacheBaseDirectory;
+ (void)setCacheBaseDirectory:(NSString *)path;

/* Creates the directory when missing and returns it. */
+ (NSString *)cacheDirectoryForKind:(NSString *)kind;

/* Returns the cached peak envelope for an asset or nil when none was
 * generated yet; outRate receives the peaks-per-second rate. */
- (NSArray<NSNumber *> *)peaksForAssetID:(NSString *)assetID
                      outPeaksPerSecond:(double *)outRate;

/* Decodes the audio track into peaks and caches them; synchronous, for
 * worker threads. Fails with VEImportErrorDomain errors. */
- (BOOL)generatePeaksForAsset:(VEMediaAsset *)asset error:(NSError **)error;

/* Returns the path where the peak file for the given asset ID is stored. */
- (NSString *)peakFilePathForAssetID:(NSString *)assetID;

@end
