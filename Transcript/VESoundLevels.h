/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEBackgroundTask;

/* How loud a file is, every hundredth of a second: enough to find a quiet
 * place for a cut between two words. Does not change. */
@interface VESoundLevels : NSObject

/* dB of full scale, -100 at the least. Outside of the file it is silent. */
- (double)levelAtTime:(double)time;
/* The loudest hundredth of a second between two times. */
- (double)highestLevelFrom:(double)from to:(double)to;
- (double)duration;

/* A byte for each hundredth of a second: dB of full scale plus 100. */
@property (nonatomic, readonly, copy) NSData *data;
- (instancetype)initWithData:(NSData *)data;

/* Reads the file with ffmpeg, for a thread of its own. Nil with an error when
 * it cannot be read, and without one when the task was cancelled. */
+ (instancetype)levelsOfFile:(NSString *)path task:(VEBackgroundTask *)task
                       error:(NSError **)error;

@end
