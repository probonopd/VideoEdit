/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

#import "VEExportSettings.h"

@class VECopyRequest;
@class VECopySource;

@interface VEExportSettings (Copying)
/* What VECopyPlan wants to know of these settings. Best Quality and Screen
 * Recording ask for quality only: a copy loses none, however many bits it
 * has. */
- (VECopyRequest *)copyRequest;
@end

/* Runs helper programs one after the other and waits for each; -cancel
 * from another thread ends the one that runs and lets no other start. */
@interface VECopyTool : NSObject

/* What the program wrote to its output, or nil when it could not be
 * started, ended with another status than 0, or was cancelled; -messages
 * then says what it complained about. */
- (NSData *)outputOfTool:(NSString *)name
               arguments:(NSArray<NSString *> *)arguments;
/* The same, but only whether it worked. */
- (BOOL)runTool:(NSString *)name arguments:(NSArray<NSString *> *)arguments;
/* What the last program wrote to its error output. */
@property (readonly, copy) NSString *messages;
- (void)cancel;
@property (readonly) BOOL isCancelled;

@end

/* Reads from a film file what VECopySource holds, with ffprobe and ffmpeg.
 * Synchronous; not for the main thread with long films (some tenths of a
 * second for each hour of film). */
@interface VECopyProbe : NSObject

/* What was read is kept for as long as the file has its size and date.
 * Never nil; nil tool for one of its own. For H.264 it also finds the
 * parameter sets, and tries whether our encoder writes the same ones when
 * it is set as the stream says its encoder (x264) was. */
+ (VECopySource *)sourceForPath:(NSString *)path tool:(VECopyTool *)tool;

/* Whether arguments as in a source's continuingEncoderArguments ask for a
 * constant quality; if not, a bitrate (-b:v) has to be added. */
+ (BOOL)encoderArgumentsSetQuality:(NSArray<NSString *> *)arguments;

/* Reads without trying the encoder, as for a piece that was just made. */
/* What +sourceForPath:tool: found out about a file earlier; nil when it
 * was not asked yet or the file changed since. Reads nothing. */
+ (VECopySource *)knownSourceForPath:(NSString *)path;

+ (VECopySource *)readPath:(NSString *)path tool:(VECopyTool *)tool;

/* A piece that we wrote, whose frame rate is known. */
+ (VECopySource *)readPieceAtPath:(NSString *)path
                    rateNumerator:(NSInteger)numerator
                  rateDenominator:(NSInteger)denominator
                             tool:(VECopyTool *)tool;

/* The parameter sets of the first picture of an H.264 file as hexadecimal
 * digits, or nil. */
+ (NSString *)parameterSetsOfPath:(NSString *)path tool:(VECopyTool *)tool;

@end
