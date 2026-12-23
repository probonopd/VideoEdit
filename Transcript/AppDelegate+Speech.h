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

- (void)showTranscript:(id)sender;
- (void)recognizeSpeech:(id)sender;

@end
