/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The transcript of an hour of speech must be as quick as that of a minute.
 * Processor time is measured, because other work may keep the machine busy.
 * Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MainWindowController.h"
#import "TimelineController.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEFilmSpeech.h"
#import "VESpeech.h"
#import "VESpeechQueue.h"
#import "VESpeechStore.h"
#import "VETestFilm.h"
#import "VETestSpeech.h"
#import "VETimeline.h"
#import "VETimelineLayout.h"
#import "VETimelineView+Words.h"
#import "VETrack.h"
#import "VETranscript.h"
#import "VETranscriptController+Edits.h"
#import "VETranscriptView.h"
#import "VideoDocument.h"

#include <time.h>

static double spent(void (^work)(void))
{
  clock_t began = clock();
  work();
  return (double)(clock() - began) * 1000.0 / CLOCKS_PER_SEC;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  NSMutableArray *words = [NSMutableArray array];
  for (int i = 0; i < 9000; i++)
    [words addObject: i % 14 == 13 ? @"end. ///"
      : [NSString stringWithFormat: @"word%d", i * 7 % 997]];
  VETestFilm *film = [[VETestFilm alloc] initWithWords: @[
    @[ @0.4, @"One." ] ] length: 16.0];
  VideoDocument *document = film.document;
  VEClip *clip = [document.project.timeline
                   trackForKind: VETrackKindMain].clips[0];
  film.asset.durationSeconds = 5600.0;
  clip.sourceOut = 5600.0;
  /* Not through the recognizer: it is not believed where the file is silent,
   * and a file with an hour of sound takes long to make. */
  VESpeech *speech = [[[VESpeech alloc]
    initWithWords: [VETestSpeechService wordsOf:
                     [words componentsJoinedByString: @" "] at: 0.4]
         language: @"en" covered: @[ @[ @0.0, @5600.0 ] ] complete: YES]
    autorelease];
  [[VESpeechStore sharedStore] keepInMemory: speech
    ofFile: [film.asset.fileURL path]
     model: [[VESpeechQueue sharedQueue] modelID] language: nil];
  [document.speech update];
  [document.timelineController refreshAfterModelChange: nil];
  VETranscriptView *text = [film text];
  [[film transcript] showTranscript];
  PASS([[text.transcript words] count] == 9000, "9000 words are there (%lu of %lu)",
       (unsigned long)[[text.transcript words] count],
       (unsigned long)[text.transcript.items count]);

  double reload = spent(^{
    [[film transcript] setShown: YES];
    [text display];
  });
  PASS(reload < 1000.0, "all of it is laid out and drawn in %.0f ms", reload);
  double scroll = spent(^{
    for (int i = 0; i < 20; i++)
      {
        [text revealItem: i * 400];
        [text display];
      }
  }) / 20.0;
  PASS(scroll < 60.0, "going somewhere takes %.1f ms", scroll);
  double play = spent(^{
    for (int i = 0; i < 50; i++)
      [document.timelineController setPlayheadTime: 2000.0 + i * 0.04];
  }) / 50.0;
  PASS(play < 20.0, "following the film takes %.1f ms a picture", play);
  double search = spent(^{ [[film transcript] searchFor: @"word70"]; });
  PASS(search < 400.0, "a search takes %.0f ms", search);
  [[film transcript] searchFor: @""];

  VETimelineView *timeline = document.mainWindowController.timelineView;
  timeline.layout.pixelsPerSecond = 150.0;
  double draw = spent(^{
    for (int i = 0; i < 20; i++)
      [timeline wordsOfClip: clip from: 200000.0 to: 201500.0];
  }) / 20.0;
  PASS(draw < 10.0, "the words on a clip cost %.1f ms", draw);

  text.selection = NSMakeRange(4000, 3);
  double cut = spent(^{
    [[film transcript] cutSelection];
    [VETestFilm run: 0.01];
  });
  PASS([[text.transcript words] count] == 8997 && cut < 3000.0,
       "a cut takes %.0f ms with everything that follows it", cut);
  [film end];
  [film release];
  [arp release];
  return 0;
}
