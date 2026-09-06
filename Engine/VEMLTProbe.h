/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEMediaAsset;

/* One-shot media inspection for the import pipeline (SPEC 6/7). Every call
 * builds its own MLT profile and producer and tears them down before
 * returning, so probes can run on arbitrary worker threads concurrently
 * without sharing any MLT state (PLAN decision 8). */
@interface VEMLTProbe : NSObject

/* Fills duration, fps, dimensions, audio properties, media type and
 * plist-safe metadata of the file into the asset. Returns NO with an
 * NSError in VEMediaEngineErrorDomain when the file cannot be opened or
 * decoded; the asset is left untouched in that case. */
+ (BOOL)probeFileAtURL:(NSURL *)url
             intoAsset:(VEMediaAsset *)asset
                 error:(NSError **)error;

@end
