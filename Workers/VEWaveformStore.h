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

/* The peak envelope of one file's sound: one value between 0 and 1 for
 * every 1/rate seconds. In the file each is two bytes after a header of
 * sixteen, so half an hour takes 360 KiB and is not parsed at all; as the
 * property list of numbers it was before it took 5 MiB and a quarter of a
 * second on the main thread. */
@interface VEPeaks : NSObject

/* From the content of a peak file, also one of the old kind. nil when it
 * is neither. */
+ (instancetype)peaksWithData:(NSData *)data;

/* The content of a peak file. A value of 32768 stands for 1. */
+ (NSData *)dataWithValues:(const uint16_t *)values
                     count:(NSUInteger)count
                      rate:(int)rate;

@property (nonatomic, readonly) double rate;
@property (nonatomic, readonly) NSUInteger count;
- (double)valueAtIndex:(NSUInteger)index;

@end

/* Posted on the main thread, with the VEFolderSize as object, when a
 * folder turned out to hold another number of bytes than was known. */
extern NSString * const VEFolderSizeDidChangeNotification;

/* How many bytes the files of a cache folder take, known without reading
 * the size of every file each time somebody asks: it is counted on a
 * thread of its own, kept, and counted again only after the folder was
 * said to have changed. */
@interface VEFolderSize : NSObject

/* The block gives the folder, which tests move. */
- (instancetype)initWithFolder:(NSString *(^)(void))folder;

/* What was counted last, 0 before the first count. Starts a count when the
 * folder changed since; the notification tells when it is done. Main
 * thread only. */
- (unsigned long long)bytes;

/* Any thread. */
- (void)contentsDidChange;

/* The folder was emptied: known without counting. Main thread only. */
- (void)setEmpty;

/* How often the files were counted, for tests. */
@property (readonly) NSUInteger countsDone;

@end

/* The object is the store; -peaksOfSoundFile: has an answer now. */
extern NSString * const VEWaveformStoreDidReadSoundFileNotification;

/* Peak data cache for the timeline's audio waveform drawing. One file per
 * asset under the Waveforms cache directory, storing a normalized mono
 * peak envelope at kVEPeaksPerSecond values per second of media.
 *
 * The same helper also owns the on-disk layout of the whole import cache
 * (Thumbnails and Waveforms subdirectories) so both caches move together
 * in tests and preferences. */
@interface VEWaveformStore : NSObject

/* YES lets ffmpeg run with low priority (nice), for sound that is read
 * while the user goes on working. */
@property (nonatomic, assign) BOOL yieldsToOthers;

+ (NSString *)cacheBaseDirectory;
+ (void)setCacheBaseDirectory:(NSString *)path;

/* Creates the directory when missing and returns it. */
+ (NSString *)cacheDirectoryForKind:(NSString *)kind;

/* Returns the cached peak envelope for an asset or nil when none was
 * generated yet; outRate receives the peaks-per-second rate. */
- (NSArray<NSNumber *> *)peaksForAssetID:(NSString *)assetID
                      outPeaksPerSecond:(double *)outRate;

/* The same without an object per value, nil when there is no file. */
- (VEPeaks *)peaksOfAssetID:(NSString *)assetID;

/* The peaks of a sound file that is no media of the project, as Enhance
 * Voice makes them. nil when they have not been read yet: that happens in
 * the background then, and the notification follows on the main thread.
 * Main thread only. */
- (VEPeaks *)peaksOfSoundFile:(NSString *)path;

/* Decodes the audio track into peaks and caches them; synchronous, for
 * worker threads. Fails with VEImportErrorDomain errors. */
- (BOOL)generatePeaksForAsset:(VEMediaAsset *)asset error:(NSError **)error;

/* Returns the path where the peak file for the given asset ID is stored. */
- (NSString *)peakFilePathForAssetID:(NSString *)assetID;

@end
