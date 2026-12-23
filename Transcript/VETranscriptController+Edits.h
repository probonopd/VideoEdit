/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETranscriptController.h"

@class VESpeechCuts;

/* What is made of the words: subtitles, chapters, and a shorter film. Every
 * change is one step to undo. */
@interface VETranscriptController (Edits)

/* Puts a subtitle under everything that is said. Asks before it replaces
 * others. */
- (void)makeSubtitles;
/* Suggests chapters after long pauses. */
- (void)suggestChapters;

/* Where the film as it is now can be cut by its words. */
- (VESpeechCuts *)cuts;

/* Cuts what is selected out of the film: the picture, all sounds, titles and
 * subtitles at that time. What comes later moves up. */
- (void)cutSelection;
/* Cuts the other attempts at the sentence that is selected. */
- (void)keepOnlyThisTake;
/* Suggests to shorten the pauses that are selected, or else all of them, and
 * says how much shorter the film gets. */
- (void)suggestShorterPauses;

/* Why an action of the menus cannot be used now, or nil. */
- (NSString *)reasonAgainstAction:(SEL)action;
/* What a term means, or nil. */
+ (NSString *)explanationOfAction:(SEL)action;
/* Whether an action is about speech. */
+ (BOOL)handlesAction:(SEL)action;

/* Asks first. */
- (void)recognizeAgain;

@end
