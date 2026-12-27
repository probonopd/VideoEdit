/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The transcript as the user meets it: beside the media library, filled bit
 * by bit while the user works, and the way to every place of the film. Needs
 * DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MainWindowController.h"
#import "TimelineController.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEFilmSpeech.h"
#import "VEMediaBrowserView.h"
#import "VEPreferences+Speech.h"
#import "VEProject.h"
#import "VESpeechQueue.h"
#import "VETestFilm.h"
#import "VETranscript.h"
#import "VETranscriptController.h"
#import "VETranscriptView.h"
#import "VideoDocument.h"
#import "ViewerController.h"

/* The first visible control below a view with this title or text. */
static id control(NSView *view, NSString *begin)
{
  if ([view isHidden])
    return nil;
  if ([view isKindOfClass: [NSButton class]]
      && [[(NSButton *)view title] hasPrefix: begin])
    return view;
  if ([view isKindOfClass: [NSTextField class]]
      && [[(NSTextField *)view stringValue] hasPrefix: begin])
    return view;
  for (NSView *sub in [view subviews])
    {
      id found = control(sub, begin);
      if (found != nil)
        return found;
    }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  VETestFilm *film = [[VETestFilm alloc] initWithWords: @[
      @[ @0.4, @"Welcome to Gershwin." ],
      @[ @5.8, @"First we open the ?setings window." ],
      @[ @12.0, @"Then we open a file." ] ] length: 16.0];
  VETranscriptController *transcript = [film transcript];
  VideoDocument *document = film.document;
  NSView *content = [[document.mainWindowController window] contentView];
  NSView *library = (NSView *)document.mainWindowController.mediaBrowser;

  PASS(![transcript isShown] && ![library isHiddenOrHasHiddenAncestor],
       "the library is what is seen first");
  [transcript showTranscript];
  PASS([transcript isShown] && [library isHiddenOrHasHiddenAncestor],
       "the transcript takes its place");
  NSButton *button = control(content, @"Recognize Speech");
  PASS(button != nil && control(content, @"The transcript shows") != nil,
       "and explains itself before anything is known");
  [film shot: @"empty.png"];

  /* --- no model --- */
  film.service.installed = nil;
  [button performClick: nil];
  [VETestFilm run: 0.7];
  button = control(content, @"Download (488 MB)");
  PASS(button != nil && [film.service.downloads count] == 0,
       "without a model it offers one with its size and fetches nothing");
  [film shot: @"model.png"];
  film.service.refusesDownloads = YES;
  [button performClick: nil];
  PASS(control(content, @"Downloading") != nil, "then it says that it does");
  [VETestFilm run: 0.2];
  PASS(control(content, @"The download did not finish. There is no") != nil,
       "a download that fails says why");
  film.service.refusesDownloads = NO;
  [control(content, @"Download (") performClick: nil];
  PASS([VETestFilm wait: ^BOOL {
         return [film.service.recognizers count] == 1; }],
       "and afterwards the recognition begins by itself");

  /* --- bit by bit --- */
  VETestRecognizer *recognizer = [film.service last];
  [recognizer say: @"Welcome to Gershwin." at: 0.4];
  [recognizer reach: 0.25];
  [VETestFilm run: 0.1];
  PASS_EQUAL([film read], @"Welcome to Gershwin. [...]",
             "the first words are there while the rest is recognized");
  PASS(control(content, @"Recognizing speech") != nil
       && control(content, @"Cancel") != nil, "with a way to stop it");
  [film shot: @"running.png"];
  [recognizer say: @"First we open the ?setings window." at: 5.8];
  [recognizer say: @"Then we open a file." at: 12.0];
  [recognizer endWithError: nil];
  [VETestFilm run: 0.1];
  PASS_EQUAL([film read], @"Welcome to Gershwin. [4.2 s] First we open the "
             @"setings window. [3.8 s] Then we open a file. [2.0 s]",
             "then all of it, with the pauses");
  PASS(control(content, @"Cancel") == nil && control(content, @"14 words"),
       "and nothing more to say");

  /* --- the way to a place --- */
  VETranscriptView *text = [film text];
  TimelineController *timeline = document.timelineController;
  [film clickItem: 4 times: 1 shift: NO];
  PASS(fabs([timeline playheadTime] - 5.8) < 0.041
       && fabs([document.viewerController position] - 5.8) < 0.041,
       "a click on a word moves the playhead there (%.2f)",
       [timeline playheadTime]);
  PASS(text.currentIndex == 4 && NSEqualRanges(text.selection,
                                               NSMakeRange(4, 1)),
       "and the word is marked as the one that is said");
  [timeline setPlayheadTime: 12.5];
  PASS(text.currentIndex == 12, "the mark goes along with the playhead");
  [film clickItem: 4 times: 1 shift: NO];
  [film clickItem: 8 times: 1 shift: YES];
  PASS(NSEqualRanges(text.selection, NSMakeRange(4, 5))
       && control(content, @"5 words selected"), "Shift selects up to a word");
  [film pressKey: NSRightArrowFunctionKey];
  PASS(NSEqualRanges(text.selection, NSMakeRange(9, 1)),
       "the arrow keys go from word to word");
  [film shot: @"transcript.png"];

  /* --- searching --- */
  [timeline setPlayheadTime: 7.0];
  [transcript searchFor: @"we open"];
  PASS(control(content, @"2 of 2") != nil, "the next place is meant");
  [transcript goToMatch: 1];
  PASS(control(content, @"1 of 2") != nil
       && fabs([timeline playheadTime] - 6.2) < 0.041,
       "it goes on at the beginning, and the film along with it");
  [film shot: @"search.png"];
  [transcript searchFor: @"nowhere"];
  PASS(control(content, @"Not found") != nil, "or says that there is none");
  [transcript searchFor: @""];

  /* --- a wrong word --- */
  [film clickItem: 8 times: 2 shift: NO];
  NSTextField *field = [text correctionField];
  PASS_EQUAL([field stringValue], @"setings",
             "a double click lets the user correct a word");
  [film shot: @"correct.png"];
  [[field currentEditor] setString: @"Settings"];
  [[document.mainWindowController window] makeFirstResponder: text];
  [VETestFilm run: 0.1];
  PASS([[text.transcript.items[8] text] isEqualToString: @"Settings"]
       && [text.transcript.items[8] isCorrected] && [text correctionField]
          == nil, "the correction is taken over");
  [document.commandStack undo];
  [timeline refreshAfterModelChange: nil];
  [VETestFilm run: 0.1];
  PASS_EQUAL([text.transcript.items[8] text], @"setings",
             "and can be undone");
  [document.commandStack redo];
  [timeline refreshAfterModelChange: nil];

  /* --- the recognition goes on while a word is being typed --- */
  [VETestFilm run: 0.1];
  VETranscript *shown = text.transcript;
  [film clickItem: 8 times: 2 shift: NO];
  field = [text correctionField];
  [[field currentEditor] setString: @"half ty"];
  void (^goesOn)(void) = ^{
    [[NSNotificationCenter defaultCenter]
      postNotificationName: VESpeechQueueDidChangeNotification
                    object: [VESpeechQueue sharedQueue]
                  userInfo: @{ @"files": @[ [film.asset.fileURL path] ] }];
    [VETestFilm run: 0.1];
  };
  goesOn();
  PASS(text.transcript == shown, "progress alone makes no new transcript");
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VECommandStackDidChangeNotification
                  object: document.commandStack];
  [VETestFilm run: 0.1];
  PASS(text.transcript != shown && [text correctionField] == field
       && [[[field currentEditor] string] isEqualToString: @"half ty"],
       "and a new one leaves the field and what is typed in it");
  [[field currentEditor] setString: @""];
  [[document.mainWindowController window] makeFirstResponder: text];
  [VETestFilm run: 0.2];
  PASS([text.transcript.items[8] isRemoved]
       && control(content, @"A removed word") != nil,
       "with nothing typed the word is struck through");
  [film clickItem: 0 times: 1 shift: NO];
  [film shot: @"removed.png"];
  [film clickItem: 8 times: 2 shift: NO];
  field = [text correctionField];
  PASS_EQUAL([field stringValue], @"setings", "it can be brought back");
  [(id)text control: field textView: nil
    doCommandBySelector: @selector(insertNewline:)];
  [VETestFilm run: 0.2];
  PASS([document.project.spokenCorrections count] == 0
       && ![text.transcript.items[8] isRemoved], "with Return");
  [document.commandStack undo];
  [document.commandStack undo];
  [timeline refreshAfterModelChange: nil];
  [VETestFilm run: 0.1];

  /* --- once more --- */
  NSUInteger times = [film.service.recognizers count];
  PASS([[transcript assetsToRecognizeAgain] count] == 1,
       "what is known can be recognized again");
  [document.speech recognizeAssetsAgain: @[ film.asset ]];
  [VETestFilm wait: ^BOOL {
    return [film.service.recognizers count] > times; }];
  recognizer = [film.service last];
  [recognizer say: @"Welcome to Gershwin." at: 0.4];
  [VETestFilm run: 0.1];
  PASS([text.transcript.items count] > 10,
       "the old words are there meanwhile");
  [recognizer say: @"First we open the seating window." at: 5.7];
  [recognizer say: @"Then we open a file." at: 12.0];
  [recognizer endWithError: nil];
  [VETestFilm run: 0.1];
  PASS([[film read] rangeOfString: @"open the Settings window."].length > 0,
       "the correction is at the new word (%s)", [[film read] UTF8String]);

  /* --- the film changes --- */
  VEClip *clip = [[document.project.timeline trackForKind: VETrackKindMain]
                   clips][0];
  clip.sourceIn = 5.0;
  [document.project.timeline packMainTrack];
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VECommandStackDidChangeNotification
                  object: document.commandStack];
  [VETestFilm run: 0.1];
  PASS([[film read] hasPrefix: @"First we open the Settings"]
       || [[film read] hasPrefix: @"[0.8 s] First"],
       "the words follow the film (%s)", [[film read] UTF8String]);

  /* --- recordings start by themselves, unless the user does not want --- */
  [VEPreferences sharedPreferences].recognizesRecordings = NO;
  [VESpeechQueue sharedQueue];
  NSUInteger asked = [film.service.recognizers count];
  [[NSFileManager defaultManager] setAttributes:
     @{ NSFileModificationDate: [NSDate dateWithTimeIntervalSince1970: 1e9] }
    ofItemAtPath: [film.asset.fileURL path] error: NULL];
  [document.speech recordingDidArrive: film.asset];
  [VETestFilm run: 0.7];
  PASS([film.service.recognizers count] == asked,
       "a recording is left alone when the user wants that");
  [VEPreferences sharedPreferences].recognizesRecordings = YES;
  [document.speech recordingDidArrive: film.asset];
  PASS([VETestFilm wait: ^BOOL {
         return [film.service.recognizers count] == asked + 1; }],
       "and recognized by itself otherwise");
  [transcript setShown: NO];
  PASS([[film text] isHidden] == NO && ![library isHiddenOrHasHiddenAncestor],
       "the library comes back");

  [film end];
  [film release];
  [arp release];
  return 0;
}
