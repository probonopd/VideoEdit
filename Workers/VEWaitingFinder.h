/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEBackgroundTask;
@class VEInputEvents;

/* Finds where nothing happens in a screen recording: the picture stands
 * still, nothing is clicked or pressed and nobody speaks. */
@interface VEWaitingFinder : NSObject

/* Pairs of seconds of the recording between two moments of it. Runs FFmpeg
 * and takes a while, so it belongs on a thread of its own; the task says
 * whether it was cancelled. Nil with an error when a file cannot be read. */
+ (NSArray<NSArray<NSNumber *> *> *)
    waitingInRecording:(NSString *)picturePath
                sounds:(NSArray<NSString *> *)soundPaths
                events:(VEInputEvents *)events
                  from:(double)from
                    to:(double)to
                  task:(VEBackgroundTask *)task
                 error:(NSError **)error;

@end

/* Follows a picture in shades of gray. A text cursor that blinks is no
 * change, but a letter that is typed is one. */
@interface VEStillness : NSObject

- (instancetype)initWithWidth:(int)width height:(int)height;
- (void)addFrame:(const unsigned char *)pixels atTime:(double)time;
/* Pairs of the first and the last time of the same picture. */
- (NSArray<NSArray<NSNumber *> *> *)ranges;

@end
