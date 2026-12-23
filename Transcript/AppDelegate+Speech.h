/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AppDelegate.h"

/* The menu items about speech, and where they lead: to the transcript of the
 * project in front. */
@interface AppDelegate (Speech)

/* What can be done with the words of the film. */
+ (void)addSpeechItemsToMenu:(NSMenu *)menu;
/* And with those that are selected. */
+ (void)addWordItemsToMenu:(NSMenu *)menu;

- (void)showTranscript:(id)sender;
- (void)recognizeSpeech:(id)sender;
- (void)recognizeSpeechAgain:(id)sender;
- (void)subtitlesFromSpeech:(id)sender;
- (void)chaptersFromPauses:(id)sender;
- (void)shortenPauses:(id)sender;
- (void)cutWords:(id)sender;
- (void)keepOnlyThisTake:(id)sender;
- (void)correctWord:(id)sender;

@end
