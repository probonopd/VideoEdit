/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEMediaAsset.h"

/* Posted on the main thread when the sound of an asset has been read and
 * its waveform can be drawn; the asset is in the user info. */
extern NSString * const VEImportQueueDidReadSoundNotification;
extern NSString * const VEImportQueueAssetKey;

/* Asynchronous import pipeline (SPEC 7): files enter in order, a few at a
 * time are probed and get their preview picture on worker threads, and the
 * batch completion delivers every finished asset plus per-file errors at
 * once, in the order of the files - always on the main thread. One bad
 * file never stops the rest of the batch.
 *
 * The sound is read after that: an asset can be used without its
 * waveform, and decoding a long recording takes seconds. The notification
 * above tells when a waveform is there. */
@interface VEImportQueue : NSObject

/* Extensions and types the import dialogs offer. One list, so File >
 * Import Media and Replace Media agree on what can be used. */
+ (NSArray<NSString *> *)importableFileTypes;

/* NO for hidden folders, the Library folders and our own caches: they hold
 * icons, previews and copies, never the films of the user. */
+ (BOOL)isUserFolder:(NSString *)path;

/* Every file below a folder, relative to it, without what lies in folders
 * that are not the user's and without hidden files. */
+ (NSArray<NSString *> *)filesInFolder:(NSString *)folder;

/* The media behind what the user handed over: files stay as they are,
 * folders are walked and the media inside them is taken (SPEC 7). */
+ (NSArray<NSURL *> *)mediaFilesInURLs:(NSArray<NSURL *> *)urls;

/* Optional progress callback, called on the main thread after each file
 * finishes with (completedCount, totalCount). */
@property (nonatomic, copy) void (^progressHandler)(NSInteger completed,
                                                    NSInteger total);

/* Optional, called on the main thread before each file is read, with its
 * place in everything that is waiting: file 3 of 12. */
@property (nonatomic, copy) void (^startHandler)(NSURL *url,
                                                 NSInteger number,
                                                 NSInteger total);

/* YES while files are being read or wait for it. Main thread only. */
@property (nonatomic, readonly) BOOL isImporting;

/* Files given while others are still being read wait for their turn.
 * Every call gets its own completion. Main thread only. */
- (void)importFiles:(NSArray<NSURL *> *)urls
  completionHandler:(void (^)(NSArray<VEMediaAsset *> *assets,
                              NSDictionary<NSURL *, NSError *> *errors))
        completion;

/* YES while sound of delivered assets is still being read. Main thread
 * only. */
@property (nonatomic, readonly) BOOL isReadingSound;

/* Reads the sound of assets that have none in the cache yet, in the
 * background. Called by the queue itself for what it imported. */
- (void)readSoundOfAssets:(NSArray<VEMediaAsset *> *)assets;

/* Leaves out the sound that nobody has begun to read; the next opening of
 * the project makes up for it. */
- (void)stopReadingSound;

/* Leaves out every file that has not been read yet. What was read so far
 * is still delivered. */
- (void)stopImporting;

/* Makes the pictures a project needs but does not carry: thumbnails and
 * waveform peaks live in caches, so a project opened on another machine,
 * by another user or after the cache was cleared has none. Assets that
 * already have theirs are left alone. Runs in the background; the
 * completion runs on the main thread (SPEC 6). */
- (void)prepareAssets:(NSArray<VEMediaAsset *> *)assets
           completion:(void (^)(NSArray<VEMediaAsset *> *prepared))completion;

/* Where pictures that came without a file are kept: the project refers to
 * them like to any other file, so they must outlast the session. */
+ (NSString *)droppedMediaDirectory;

/* Import raw image/video data, such as a picture dragged out of a web
 * page. Saves it as a file with the given extension in the directory
 * above, then processes that like a normal file import. */
- (void)importData:(NSData *)data
      withExtension:(NSString *)extension
  completionHandler:(void (^)(NSArray<VEMediaAsset *> *assets,
                              NSDictionary<NSURL *, NSError *> *errors))
        completion;

@end
