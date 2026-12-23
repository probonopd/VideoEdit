/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Media types as used by the library; images carry duration 0 and encode
 * their timeline display duration on the clip instead (SPEC 21). */
typedef NS_ENUM(NSInteger, VEMediaType)
{
  VEMediaTypeVideo = 0,
  VEMediaTypeAudio = 1,
  VEMediaTypeImage = 2
};

/* One imported media file. Pure data: probing (duration, dimensions, audio
 * info) is filled in by the import worker, never by this class. */
@interface VEMediaAsset : NSObject <NSCopying>

@property (nonatomic, copy) NSString *uniqueID;
@property (nonatomic, copy) NSString *name;
/* Atomic, as the path of the preview below is: threads that read the file
 * ask for it while the film is edited. */
@property (atomic, copy) NSURL *fileURL;
@property (nonatomic, assign) VEMediaType mediaType;

/* Seconds; always 0 for images. */
@property (nonatomic, assign) double durationSeconds;
@property (nonatomic, assign) int width;
@property (nonatomic, assign) int height;
@property (nonatomic, assign) double framesPerSecond;

@property (nonatomic, assign) BOOL hasAudio;
@property (nonatomic, assign) int audioSampleRate;
@property (nonatomic, assign) int audioChannels;

/* Path of the cached thumbnail image generated at import time. */
@property (atomic, copy) NSString *thumbnailPath;
@property (nonatomic, assign) long long fileSizeBytes;
@property (nonatomic, copy) NSDate *creationDate;

/* Proxy URL for reduced-quality preview; nil if no proxy generated. */
@property (nonatomic, copy) NSURL *proxyURL;

/* Probe metadata (codec, bitrate, ...). Values must be plist-safe because
 * they travel through the project file verbatim. */
@property (nonatomic, copy) NSDictionary *metadata;

/* Returns YES when fileURL is set and the referenced file exists on disk. */
@property (nonatomic, readonly) BOOL fileExists;

+ (instancetype)assetWithSerializedRepresentation:(NSDictionary *)dict;
- (NSDictionary *)serializedRepresentation;

@end
