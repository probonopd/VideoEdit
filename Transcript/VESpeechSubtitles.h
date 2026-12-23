/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VESubtitle;
@class VETranscript;

/* Makes subtitles of a transcript that can be read at ease: no more than two
 * lines, breaks where a sentence, a part of it or a pause ends, up as long as
 * reading takes. */
@interface VESpeechSubtitles : NSObject

+ (NSArray<VESubtitle *> *)subtitlesOfTranscript:(VETranscript *)transcript
                                      filmLength:(double)length;

/* A text in one or two lines, about equally long. */
+ (NSString *)linesOfText:(NSString *)text;

@end

/* A place where a chapter may begin. */
@interface VEChapterPlace : NSObject
@property (nonatomic, assign) double time;
@property (nonatomic, copy) NSString *label;

/* After the pauses of at least so many seconds that follow a whole sentence,
 * at least half a minute apart, and at the beginning of the film. The label
 * are the first words that are said there. A guess, for a person to choose
 * from. */
+ (NSArray<VEChapterPlace *> *)placesInTranscript:(VETranscript *)transcript
                                   afterPausesOf:(double)seconds;
@end
