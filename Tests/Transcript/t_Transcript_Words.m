/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The words outside of the transcript: on the clips in the timeline and in
 * the search of the library. Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MainWindowController.h"
#import "TimelineController.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEMediaAsset.h"
#import "VEMediaBrowserView.h"
#import "VEProject.h"
#import "VEProject+Speech.h"
#import "VETestFilm.h"
#import "VETimeline.h"
#import "VETimelineLayout.h"
#import "VETimelineView+Words.h"
#import "VETrack.h"
#import "VETranscript.h"
#import "VETranscriptController.h"
#import "VETranscriptView.h"
#import "VideoDocument.h"

/* What is written on a clip as far as it can be seen between two times. */
static NSString *written(VETimelineView *view, VEClip *clip, double from,
                         double to)
{
  NSMutableArray *words = [NSMutableArray array];
  for (NSArray *word in
         [view wordsOfClip: clip from: [view.layout xForTime: from]
                        to: [view.layout xForTime: to]])
    [words addObject: word[0]];
  return [words componentsJoinedByString: @" "];
}

static void search(VEMediaBrowserView *library, NSString *text)
{
  [[library searchField] setStringValue: text];
  [[library searchField] sendAction: [[library searchField] action]
                                 to: [[library searchField] target]];
}

static NSArray *shown(VEMediaBrowserView *library)
{
  return [library valueForKey: @"_displayed"];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  VETestFilm *film = [[VETestFilm alloc] initWithWords: @[
      @[ @0.4, @"Welcome to Gershwin." ],
      @[ @5.8, @"First we open the setings window." ],
      @[ @12.0, @"Then we open a file." ] ] length: 16.0];
  VideoDocument *document = film.document;
  VETimelineView *timeline = document.mainWindowController.timelineView;
  VEMediaBrowserView *library = document.mainWindowController.mediaBrowser;
  VEClip *clip = [document.project.timeline
                   trackForKind: VETrackKindMain].clips[0];
  timeline.layout.pixelsPerSecond = 150.0;
  NSRect rect = NSMakeRect([timeline.layout xForTime: 0.0], 0, 2400, 58);
  [timeline lockFocus];
  PASS([timeline drawWordsOfClip: clip inRect: rect] == 0.0,
       "a clip whose words are not known looks as always");
  [timeline unlockFocus];
  library.assets = document.project.assets;
  search(library, @"open the");
  PASS([shown(library) count] == 0, "and is not found by them");
  search(library, @"");

  [film recognize];
  [document.timelineController refreshAfterModelChange: nil];
  timeline.layout.pixelsPerSecond = 150.0;
  PASS_EQUAL(written(timeline, clip, 0.0, 16.0),
             @"Welcome to Gershwin. First we open the setings window. Then we "
             @"open a file.", "the words are written on the clip");
  NSArray *words = [timeline wordsOfClip: clip from: 0 to: 3000];
  PASS(fabs([words[3][1] doubleValue] - [timeline.layout xForTime: 5.8])
         <= 1.0, "each where it is said");
  PASS_EQUAL(written(timeline, clip, 5.9, 7.0),
             @"First we open", "only those that can be seen");
  [timeline lockFocus];
  CGFloat height = [timeline drawWordsOfClip: clip inRect: rect];
  PASS(height > 8.0 && height < 25.0, "in a line of its own (%.0f)", height);
  PASS([timeline drawWordsOfClip: clip
                          inRect: NSMakeRect(0, 0, 2400, 30)] == 0.0,
       "a low track has no room for them");
  timeline.layout.pixelsPerSecond = 40.0;
  PASS([timeline drawWordsOfClip: clip inRect: rect] == 0.0,
       "and nobody could read them when zoomed out");
  [timeline unlockFocus];
  timeline.layout.pixelsPerSecond = 150.0;
  [timeline setNeedsDisplay: YES];
  [VETestFilm run: 0.2];
  [film shot: @"timeline.png"];

  search(library, @"OPEN the");
  PASS([shown(library) count] == 1,
       "the library finds what is said in the media");
  search(library, @"close the");
  PASS([shown(library) count] == 0, "and nothing else");
  search(library, @"talk");
  PASS([shown(library) count] == 1, "names are found as before");
  VETranscriptItem *wrong = nil;
  [[film transcript] showTranscript];
  for (VETranscriptItem *item in film.text.transcript.items)
    if ([item.text isEqualToString: @"setings"])
      wrong = item;
  document.project.spokenCorrections =
    [document.project correctionsWithText: @"Settings" forItem: wrong];
  search(library, @"settings");
  PASS([shown(library) count] == 1, "corrected words count");

  /* Gone from the film, the media still says it. */
  [document.commandStack executeCommand: [[[VERemoveClipsCommand alloc]
    initWithTimeline: document.project.timeline
             clipIDs: @[ clip.uniqueID ]] autorelease]];
  search(library, @"file");
  PASS([shown(library) count] == 1,
       "media that the film does not use is found as well");

  [film end];
  PASS(written(timeline, clip, 0.0, 16.0).length == 0,
       "a view that outlives the project knows nothing more");
  [film release];
  [arp release];
  return 0;
}
