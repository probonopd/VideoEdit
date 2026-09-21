/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEMediaAsset.h"

/* Asynchronous import pipeline (SPEC 7): files enter in order, each is
 * probed, thumbnailed and waveform-analyzed on a serial worker thread,
 * and the batch completion delivers every finished asset plus per-file
 * errors at once - always on the main thread. One bad file never stops
 * the rest of the batch. */
@interface VEImportQueue : NSObject

/* Extensions and types the import dialogs offer. One list, so File >
 * Import Media and Replace Media agree on what can be used. */
+ (NSArray<NSString *> *)importableFileTypes;

/* The media behind what the user handed over: files stay as they are,
 * folders are walked and the media inside them is taken (SPEC 7). */
+ (NSArray<NSURL *> *)mediaFilesInURLs:(NSArray<NSURL *> *)urls;

/* Optional progress callback, called on the main thread after each file
 * finishes with (completedCount, totalCount). */
@property (nonatomic, copy) void (^progressHandler)(NSInteger completed,
                                                    NSInteger total);

- (void)importFiles:(NSArray<NSURL *> *)urls
  completionHandler:(void (^)(NSArray<VEMediaAsset *> *assets,
                              NSDictionary<NSURL *, NSError *> *errors))
        completion;

/* Makes the pictures a project needs but does not carry: thumbnails and
 * waveform peaks live in caches, so a project opened on another machine,
 * by another user or after the cache was cleared has none. Assets that
 * already have theirs are left alone. Runs in the background; the
 * completion runs on the main thread (SPEC 6). */
- (void)prepareAssets:(NSArray<VEMediaAsset *> *)assets
           completion:(void (^)(NSArray<VEMediaAsset *> *prepared))completion;

/* Import raw image/video data. Saves to temp file with given extension,
 * then processes like a normal file import. */
- (void)importData:(NSData *)data
      withExtension:(NSString *)extension
  completionHandler:(void (^)(NSArray<VEMediaAsset *> *assets,
                              NSDictionary<NSURL *, NSError *> *errors))
        completion;

@end
