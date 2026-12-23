/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class NSTask;

/* How fast this computer reads the pictures of a film, measured: a second
 * of it is decoded from a keyframe in the middle and the processor time
 * that took is counted. Whether a film needs a proxy is decided from this
 * and from how far its keyframes are apart, never from its size alone: a
 * 4K film with a keyframe every second plays well on a fast machine, and
 * a Full HD one with a keyframe every ten seconds scrubs badly on a slow
 * one.
 *
 * The answer is that of the machine as it is: processor time is counted,
 * not the clock, so that other work going on at the same moment changes
 * it little. */
@interface VEDecodeSpeed : NSObject

/* Pictures decoded and the processor seconds that took. */
@property (nonatomic, assign) int frames;
@property (nonatomic, assign) double processorSeconds;
/* Pictures from one keyframe to the next, the longest stretch seen. */
@property (nonatomic, assign) int keyframeDistance;
/* The film's own rate. */
@property (nonatomic, assign) double framesPerSecond;
/* Pictures with transparency: a proxy would lose it. */
@property (nonatomic, assign) BOOL hasAlpha;
/* Lines of the picture as it is shown, the shorter side. */
@property (nonatomic, assign) int shorterSide;

/* Measures a film. Takes seconds for a heavy one; never on the main
 * thread. The programs it starts are handed to the block (which may be
 * nil) so that the caller can hold or end them. nil with an error when
 * the file has no pictures that can be decoded. */
+ (VEDecodeSpeed *)measureFile:(NSString *)path
                 durationSeconds:(double)duration
                         started:(void (^)(NSTask *task))started
                           error:(NSError **)error;

/* Pictures a second this computer decodes, with the processors it has. */
- (double)decodedPerSecond;
+ (double)decodedPerSecondForFrames:(int)frames
                    processorSeconds:(double)seconds
                          processors:(NSUInteger)processors;

/* The rule. A film plays badly when its pictures cannot be decoded at
 * least twice as fast as they are shown (the rest of the time is needed
 * to scale, to mix and to draw them), or when getting from a keyframe to
 * the next one takes more than a fifth of a second: a step while
 * scrubbing then takes about half a second. */
+ (BOOL)playsBadlyAtFramesPerSecond:(double)framesPerSecond
                    decodedPerSecond:(double)decoded
                    keyframeDistance:(int)distance;
- (BOOL)playsBadly;

/* A proxy is 540 lines; a film that is not larger gains nothing, and one
 * with transparency would lose it. */
- (BOOL)canHaveProxy;

- (NSDictionary *)plist;
+ (VEDecodeSpeed *)speedWithPlist:(NSDictionary *)plist;

@end
