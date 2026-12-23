/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

#import "VoiceEnhanceChain.h"
#import "VoiceEnhanceSettings.h"

extern NSString * const VoiceEnhancerErrorDomain;

/* What ffmpeg said about it, for a log or a details button; may be missing. */
extern NSString * const VoiceEnhancerDetailKey;

/* The localized description of each error is an English sentence, which is
 * also the key to look up its translation with. */
typedef NS_ENUM(NSInteger, VoiceEnhancerError)
{
  VoiceEnhancerErrorCancelled = 1,
  /* There is no ffmpeg at the path, or it does not start. */
  VoiceEnhancerErrorNoFFmpeg,
  /* This ffmpeg was built without one of the filters. */
  VoiceEnhancerErrorMissingFilter,
  /* The file for the noise reduction is not there or is no model. */
  VoiceEnhancerErrorNoModel,
  VoiceEnhancerErrorUnreadableInput,
  /* The file has no sound, or not as many sound streams. */
  VoiceEnhancerErrorNoSound,
  VoiceEnhancerErrorDiskFull,
  VoiceEnhancerErrorCannotWrite,
  VoiceEnhancerErrorFailed
};

/* Processes one sound stream of one file into a WAV file of 16 bits and
 * 48 kHz, with one channel when both sides have the same sound, else two. The
 * result is exactly as long as the original and nothing in it is moved. The
 * original is only read.
 *
 * The output has its name only when it is complete. An object does its work
 * once. */
@interface VoiceEnhancer : NSObject

- (instancetype)initWithFFmpegPath:(NSString *)ffmpegPath
                         modelPath:(NSString *)modelPath
                         inputPath:(NSString *)inputPath
                        outputPath:(NSString *)outputPath
                          settings:(VoiceEnhanceSettings *)settings;

/* Which sound stream of the input, counted from 0, which is the default. */
@property (nonatomic, assign) NSInteger streamIndex;

/* Writes one voice to both sides where the file would be mono. Programs do
 * not agree on how loud mono is in stereo: some turn it down by 3 dB. */
@property (nonatomic, assign) BOOL alwaysStereo;

/* Both are called on the main thread, whose run loop has to run for it.
 * Progress goes from 0 to 1. The end comes exactly once, with nil when the
 * file is there. */
@property (nonatomic, copy) void (^progressHandler)(double progress);
@property (nonatomic, copy) void (^completionHandler)(NSError *error);

/* Works on a thread of its own and keeps itself alive until the end. */
- (void)start;

/* The same on the calling thread, without calling the handlers. */
- (BOOL)run:(NSError **)error;

/* From any thread. The end comes with VoiceEnhancerErrorCancelled, unless
 * the work was already done. */
- (void)cancel;

@property (atomic, readonly) double progress;

/* What was found out about the sound; complete at the end. */
@property (nonatomic, readonly) VoiceEnhanceMeasurement measurement;

/* The files that a run leaves behind when the whole process was killed
 * have this in their name and can be deleted. */
+ (NSString *)unfinishedFileMark;

@end
