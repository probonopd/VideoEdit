/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEMediaAsset.h"

/* Error domain and codes shared by the whole import pipeline. Lives with
 * the probe worker because every pipeline stage fails through the same
 * user-oriented error contract (SPEC 38). */
extern NSString * const VEImportErrorDomain;

typedef NS_ENUM(NSInteger, VEImportError)
{
  /* The file exists but its contents could not be understood. */
  VEImportErrorUnsupportedFile = 1,
  /* The file could not be read at all (missing, unreadable). */
  VEImportErrorProbeFailed = 2,
  /* Thumbnail or waveform generation failed; asset stays usable. */
  VEImportErrorAnalysisFailed = 3
};

/* Fills a VEMediaAsset from the media file at asset.fileURL using the
 * ffprobe CLI. Runs synchronously - call it from worker threads only.
 *
 * On success every descriptive field of the asset is filled: uniqueID
 * (when empty), name, mediaType, durationSeconds (0 for images per model
 * convention), dimensions, frame rate, audio properties, file size,
 * creation date and a plist-safe metadata dictionary. On failure returns
 * NO and produces an NSError in VEImportErrorDomain whose message is
 * phrased for users, never for tools. No guessing about formats. */
@interface VEProbeWorker : NSObject

- (BOOL)probeAsset:(VEMediaAsset *)asset error:(NSError **)error;

/* Whether a preview picture can be made of an asset: of films and photos,
 * and of a song that carries its cover, which the probe notes in the
 * metadata. Asking ffmpeg for the picture of plain sound starts it only
 * to hear that there is none. */
+ (BOOL)assetHasPicture:(VEMediaAsset *)asset;

/* File name endings of still pictures, in small letters. */
+ (NSSet<NSString *> *)pictureExtensions;

@end
