/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Short runs of FFmpeg around a recording. */
@interface VECaptureTools : NSObject

/* What FFmpeg prints to its standard output; nil when it is not there. */
+ (NSString *)outputOfFFmpegWithArguments:(NSArray<NSString *> *)arguments;

/* The kinds of devices FFmpeg can record from here ("x11grab", "v4l2",
 * "pulse", ...). */
+ (NSSet<NSString *> *)inputDevices;

/* Runs FFmpeg to its end. On failure the reason is what it said last. */
+ (BOOL)runFFmpegWithArguments:(NSArray<NSString *> *)arguments
                        reason:(NSString **)reason;

/* How long the first stream of a media file is, in seconds; 0 when that
 * cannot be read. A file that was cut off has no length in its header, so
 * its packets are looked at. */
+ (double)lengthOfFile:(NSString *)path;

@end
