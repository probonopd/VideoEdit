/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEMediaEngine.h"
#import "VEProjectSettings.h"

/* Progress callback: fractionComplete in 0..1, elapsedSeconds since the
 * melt process started. Always delivered on the main thread. */
typedef void (^VEExportProgressBlock)(double fractionComplete,
                                      double elapsedSeconds);

/* Completion callback: outputURL as given, error nil on success.
 * Always delivered on the main thread, exactly once. */
typedef void (^VEExportCompletionBlock)(NSURL *outputURL, NSError *error);

/* Export settings dictionary keys; all values are NSString/NSNumber and
 * all keys are optional (sane codec/container defaults apply). */
extern NSString * const VEExportWidthKey;         /* NSNumber, pixels */
extern NSString * const VEExportHeightKey;        /* NSNumber, pixels */
extern NSString * const VEExportFPSKey;           /* NSNumber */
extern NSString * const VEExportVideoCodecKey;    /* default "libx264" */
extern NSString * const VEExportAudioCodecKey;    /* default "aac" */
extern NSString * const VEExportVideoBitrateKey;  /* e.g. @"8M" */
extern NSString * const VEExportAudioBitrateKey;  /* e.g. @"192k" */
extern NSString * const VEExportFormatKey;        /* container, "mp4" */
extern NSString * const VEExportGpuTypeKey;       /* NSNumber, VEExportGpuType */
extern NSString * const VEExportCodecKey;         /* NSNumber, VEExportCodec */
extern NSString * const VEExportGOPKey;           /* NSNumber, keyframe interval in frames */
extern NSString * const VEExportWatermarkEnabledKey;   /* NSNumber BOOL */
extern NSString * const VEExportWatermarkTextKey;     /* NSString */
extern NSString * const VEExportWatermarkImagePathKey; /* NSString */
extern NSString * const VEExportWatermarkPositionKey; /* NSNumber, VEExportWatermarkPosition */
extern NSString * const VEExportWatermarkOpacityKey;  /* NSNumber double 0.0-1.0 */
extern NSString * const VEExportAudioOnlyKey;         /* NSNumber BOOL */
extern NSString * const VEExportIncludeChaptersKey;   /* NSNumber BOOL */

typedef NS_ENUM(NSInteger, VEExportWatermarkPosition)
{
  VEExportWatermarkPositionTopLeft = 0,
  VEExportWatermarkPositionTopRight,
  VEExportWatermarkPositionBottomLeft,
  VEExportWatermarkPositionBottomRight,
  VEExportWatermarkPositionCenter
};

/* Background export runner: renders an MLT XML string (as produced by
 * -mltXMLString on the engine) to a media file by driving the external
 * `melt` CLI. The XML travels through a temp file so the graph is frozen
 * at start time and later edits cannot corrupt a running export.
 *
 * Concurrency model: one worker thread runs the process supervisor, one
 * reader thread drains both output pipes via select(); progress and
 * completion blocks hop to the main thread with performSelectorOnMain-
 * Thread. Deliberately no dispatch queues anywhere so cancellation stays
 * synchronous and debuggable. */
@interface VEExportTask : NSObject

- (instancetype)initWithXMLString:(NSString *)xmlString
                        outputURL:(NSURL *)outputURL
                         settings:(NSDictionary *)settings;

@property (nonatomic, copy) VEExportProgressBlock progressHandler;
@property (nonatomic, copy) VEExportCompletionBlock completionHandler;

/* YES between -start and the completion call. */
@property (nonatomic, readonly, getter=isRunning) BOOL running;

/* Best-known completion fraction of the running export (0..1); 0 before
 * melt reports anything. */
@property (nonatomic, readonly) double progress;

/* Starts the export; does nothing if already started or if no completion
 * handler was set (a fire-and-forget export would be unobservable). */
- (void)start;

/* Asks melt to terminate; the completion handler then reports
 * VEMediaEngineErrorCancelled on the main thread. No-op after completion.
 */
- (void)cancel;

/* GPU acceleration detection and utility methods. */
+ (NSString *)pathOfExecutable:(NSString *)name;
+ (BOOL)vaapiAvailable;
+ (BOOL)nvencAvailable;

@end
