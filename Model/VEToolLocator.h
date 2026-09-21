/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Finds the helper programs VideoEdit runs (ffmpeg, ffprobe, melt). They
 * sit in different places on Linux and on the BSDs, so nothing may assume
 * a fixed path; a program that is not installed has to be reported rather
 * than handed to NSTask, which raises on a launch path that is not
 * there. */
@interface VEToolLocator : NSObject

/* The first executable of that name on PATH, or nil. */
+ (NSString *)pathOfExecutable:(NSString *)name;

@end
