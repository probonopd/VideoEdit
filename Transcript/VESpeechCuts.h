/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VETranscript;

/* Turns what is selected in a transcript into times that can be cut out of
 * the film. All ranges are pairs of seconds of the film, whole pictures, in
 * order and apart from each other. */
@interface VESpeechCuts : NSObject

/* How loud the film is at a time, in dB; NAN when it is not known. */
- (instancetype)initWithTranscript:(VETranscript *)transcript
                   framesPerSecond:(double)fps
                        filmLength:(double)length
                             level:(double (^)(double time))level;

/* Cuts out some items. The times of recognized words are not exact, so each
 * cut goes to the quietest place near by, never beyond the middle of a word
 * that stays. */
- (NSArray<NSArray<NSNumber *> *> *)rangesOfItems:(NSRange)items;
- (NSArray<NSArray<NSNumber *> *> *)
    rangesOfItemGroups:(NSArray<NSValue *> *)groups;

/* Takes the middle out of pauses, so that this many seconds are left. Those
 * that are not longer, and those in which something may be said that was not
 * recognized yet, have none. */
- (NSArray<NSNumber *> *)pausesLongerThan:(double)seconds;
- (NSArray<NSArray<NSNumber *> *> *)
    rangesOfPauses:(NSArray<NSNumber *> *)pauses leaving:(double)seconds;

+ (double)lengthOfRanges:(NSArray<NSArray<NSNumber *> *> *)ranges;

@end
