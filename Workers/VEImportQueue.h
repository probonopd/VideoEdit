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

/* Optional progress callback, called on the main thread after each file
 * finishes with (completedCount, totalCount). */
@property (nonatomic, copy) void (^progressHandler)(NSInteger completed,
                                                    NSInteger total);

- (void)importFiles:(NSArray<NSURL *> *)urls
  completionHandler:(void (^)(NSArray<VEMediaAsset *> *assets,
                              NSDictionary<NSURL *, NSError *> *errors))
        completion;

/* Import raw image/video data. Saves to temp file with given extension,
 * then processes like a normal file import. */
- (void)importData:(NSData *)data
      withExtension:(NSString *)extension
  completionHandler:(void (^)(NSArray<VEMediaAsset *> *assets,
                              NSDictionary<NSURL *, NSError *> *errors))
        completion;

@end
