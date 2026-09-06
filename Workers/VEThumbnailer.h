/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEMediaAsset.h"

/* Generates the library thumbnail for an asset: a 320px-wide PNG named
 * after the asset ID inside the Thumbnails cache directory. Synchronous
 * by design - call from worker threads. The write is atomic so a crash
 * never leaves a half-written thumbnail in place (SPEC 7). */
@interface VEThumbnailer : NSObject

- (BOOL)generateThumbnailForAsset:(VEMediaAsset *)asset
                            error:(NSError **)error;

@end
