/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The sound of a WAV file, for measuring. */
@interface VoiceTestSound : NSObject

@property (nonatomic, readonly) NSUInteger channels;
@property (nonatomic, readonly) double rate;
/* Of each channel. */
@property (nonatomic, readonly) long long count;

/* Any file ffmpeg reads, at its own rate and channels. */
+ (instancetype)soundOfFile:(NSString *)path;

/* RMS of the first channel between two times, in dB; -120 for silence. */
- (double)levelFrom:(double)start to:(double)end;
- (double)peak;
/* The loudness in LUFS of the whole, heard from two loudspeakers. */
+ (double)loudnessOfFile:(NSString *)path;
/* By how many milliseconds this sound comes later than another one that
 * has the same rate, found by comparing up to 50 ms in either direction. */
- (double)delayBehind:(VoiceTestSound *)other;

/* A fresh directory that is gone after the test, ffmpeg, and running it. */
+ (NSString *)directory;
+ (void)removeDirectory;
+ (NSString *)ffmpeg;
+ (NSString *)runFFmpeg:(NSArray<NSString *> *)arguments;

/* Three sentences of a synthetic voice, each at its own level in dB, with
 * pauses of silence; times gets the start and the end of each one. */
+ (NSString *)writeSentencesNamed:(NSString *)name
                           levels:(const double[3])levels
                            times:(double[3][2])times;
/* The same file with hiss and hum added. */
+ (NSString *)addNoiseTo:(NSString *)path;

@end
