/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Times as the editor shows them: hours, minutes, seconds and the frame
 * inside the second. One place for it, so the viewer, the inspector and
 * everything else name the same moment the same way. */
@interface VETimecode : NSObject

/* "HH:MM:SS:FF" for a time in seconds; times before the start read as
 * zero. Without a frame rate the frame part is zero. */
+ (NSString *)stringFromSeconds:(double)seconds fps:(double)fps;

/* Reads "HH:MM:SS:FF", "MM:SS" or a plain number of seconds back.
 * Returns a negative number for anything else, rather than guessing. */
+ (double)secondsFromString:(NSString *)text fps:(double)fps;

@end
