/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AppDelegate+Speech.h"

#import "MainWindowController.h"
#import "VETranscriptController+Edits.h"
#import "VETranscriptTexts.h"
#import "VETranscriptView.h"
#import "VideoDocument.h"

/* Passes an action on to the transcript of the project in front. */
#define TO_TRANSCRIPT(action, method) \
- (void)action(id)sender \
{ \
  (void)sender; \
  [[self transcriptInFront] method]; \
}

/* The same for what asks something: from a menu it waits until the menu is
 * closed, which would otherwise stay open behind the dialog. Only in the
 * default mode, or it would begin once more inside its own dialog. */
#define ASKS_IN_TRANSCRIPT(action, method) \
- (void)action(id)sender \
{ \
  if (sender == nil) \
    [[self transcriptInFront] method]; \
  else \
    [[self transcriptInFront] performSelector: @selector(method) \
                                   withObject: nil afterDelay: 0.0]; \
}

@implementation AppDelegate (Speech)

+ (void)addSpeechItemsToMenu:(NSMenu *)menu
{
  [menu addItemWithTitle: TL(@"Recognize Speech")
                  action: @selector(recognizeSpeech:) keyEquivalent: @""];
  [menu addItemWithTitle: TL(@"Recognize Again...")
                  action: @selector(recognizeSpeechAgain:) keyEquivalent: @""];
  [menu addItem: [NSMenuItem separatorItem]];
  [menu addItemWithTitle: TL(@"Subtitles from Speech")
                  action: @selector(subtitlesFromSpeech:) keyEquivalent: @""];
  [menu addItemWithTitle: TL(@"Chapters from Pauses...")
                  action: @selector(chaptersFromPauses:) keyEquivalent: @""];
  [menu addItemWithTitle: TL(@"Shorten Pauses...")
                  action: @selector(shortenPauses:) keyEquivalent: @""];
}

+ (void)addWordItemsToMenu:(NSMenu *)menu
{
  [menu addItemWithTitle: TL(@"Ripple Delete Words")
                  action: @selector(cutWords:) keyEquivalent: @""];
  [menu addItemWithTitle: TL(@"Keep Only This Take")
                  action: @selector(keepOnlyThisTake:) keyEquivalent: @""];
  [menu addItemWithTitle: TL(@"Correct Word...")
                  action: @selector(correctWord:) keyEquivalent: @""];
}

- (VETranscriptController *)transcriptInFront
{
  return [self currentVideoDocument].mainWindowController
    .transcriptController;
}

TO_TRANSCRIPT(showTranscript:, showTranscript)
ASKS_IN_TRANSCRIPT(recognizeSpeech:, recognizeSpeech)
ASKS_IN_TRANSCRIPT(recognizeSpeechAgain:, recognizeAgain)
ASKS_IN_TRANSCRIPT(subtitlesFromSpeech:, makeSubtitles)
ASKS_IN_TRANSCRIPT(chaptersFromPauses:, suggestChapters)
ASKS_IN_TRANSCRIPT(shortenPauses:, suggestShorterPauses)
TO_TRANSCRIPT(cutWords:, cutSelection)
TO_TRANSCRIPT(keepOnlyThisTake:, keepOnlyThisTake)

- (void)correctWord:(id)sender
{
  (void)sender;
  VETranscriptView *text = [[self transcriptInFront] transcriptView];
  if (text.selection.length == 1)
    [text correctItem: text.selection.location];
}

@end
