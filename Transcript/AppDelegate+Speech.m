/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AppDelegate+Speech.h"

#import "MainWindowController.h"
#import "VETranscriptController.h"
#import "VETranscriptTexts.h"
#import "VideoDocument.h"

@interface AppDelegate (Document)
- (VideoDocument *)currentVideoDocument;
@end

@implementation AppDelegate (Speech)

+ (void)addSpeechItemsToMenu:(NSMenu *)menu
{
  [menu addItemWithTitle: TL(@"Recognize Speech")
                  action: @selector(recognizeSpeech:) keyEquivalent: @""];
}

- (VETranscriptController *)transcriptInFront
{
  return [self currentVideoDocument].mainWindowController
    .transcriptController;
}

- (void)showTranscript:(id)sender
{
  (void)sender;
  [[self transcriptInFront] showTranscript];
}

- (void)recognizeSpeech:(id)sender
{
  (void)sender;
  [[self transcriptInFront] recognizeSpeech];
}

@end
