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
extern NSString * const VEExportVideoCodecKey;    /* encoder name, used as-is */
extern NSString * const VEExportAudioCodecKey;    /* default "aac" */
extern NSString * const VEExportVideoBitrateKey;  /* NSNumber, kbit/s */
extern NSString * const VEExportAudioBitrateKey;  /* NSNumber, kbit/s */
extern NSString * const VEExportFormatKey;        /* container, "mp4" */
/* NSNumber, VEExportGpuType; default None. Auto uses the first hardware
 * encoder of the codec whose probe encode succeeds, else software; an
 * explicit type whose encoder fails the probe fails the export with
 * VEMediaEngineErrorServiceUnavailable. */
extern NSString * const VEExportGpuTypeKey;
extern NSString * const VEExportCodecKey;         /* NSNumber, VEExportCodec; default H.264 */
extern NSString * const VEExportGOPKey;           /* NSNumber, keyframe interval in frames */
/* How much time the H.264 software encoder takes for a frame: veryfast,
 * faster, fast, medium or slow, the names x264 has for it. Without it the
 * encoder's own choice, medium. */
extern NSString * const VEExportEncoderPresetKey;
extern NSString * const VEExportWatermarkEnabledKey;   /* NSNumber BOOL */
extern NSString * const VEExportWatermarkTextKey;     /* NSString */
extern NSString * const VEExportWatermarkImagePathKey; /* NSString */
extern NSString * const VEExportWatermarkPositionKey; /* NSNumber, VEExportWatermarkPosition */
extern NSString * const VEExportWatermarkOpacityKey;  /* NSNumber double 0.0-1.0 */
extern NSString * const VEExportAudioOnlyKey;         /* NSNumber BOOL */
/* NSNumber BOOL, for the caller: melt writes no chapters, so whoever
 * starts the export adds them to the finished file. */
extern NSString * const VEExportIncludeChaptersKey;

/* NSArray of "name=value" NSStrings that are given to melt's consumer after
 * all others as they are, for a caller that renders a part of a film (its
 * sound alone, some of its frames) and joins the parts itself. */
extern NSString * const VEExportConsumerArgumentsKey;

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
 * at start time and later edits cannot corrupt a running export. The files
 * that were written for the graph go with the task: an XML string can be
 * exported once.
 *
 * Concurrency model: one worker thread probes encoders, then launches and
 * supervises melt, one reader thread drains both output pipes via
 * select(); progress and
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
/* What melt was started with, nil before it was. */
@property (nonatomic, readonly) NSArray<NSString *> *meltArguments;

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
