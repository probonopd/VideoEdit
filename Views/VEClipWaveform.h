/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEClip;
@class VEPeaks;

/* How far a level reaches up, both between 0 and 1. The ear hears levels in
 * decibels: drawn as the numbers they are, speech at its usual level is a
 * line with bumps, and only what is about to distort fills the clip. */
extern double VEWaveformHeight(double level);

/* The sound of a clip as it is heard in the film, from the peaks of its
 * file: with gain, volume, its keyframes, fades and the loudness
 * normalization. Other clips (ducking) and effects that change the tone
 * leave the drawing as it is, and so does muting. */
@interface VEClipWaveform : NSObject

- (instancetype)initWithClip:(VEClip *)clip peaks:(VEPeaks *)peaks;

/* The loudest level between two times of the timeline, where 1 is as loud
 * as it can be; negative behind the end of the sound. */
- (double)levelFrom:(double)start to:(double)end;

@end
