/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The toolbar's Play item said "Pause" after playback had stopped, because
 * it only changed when it was clicked itself: starting or stopping from the
 * transport buttons, the menu, the space bar or the end of the film left it
 * behind. It must follow the viewer however playback starts and stops.
 * Needs DISPLAY: toolbar items build buttons. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "MainWindowController.h"
#import "ViewerController.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "TimelineController.h"
#import "VEClip.h"
#import "VERecoveryStore.h"

@interface MainWindowController (PlayButtonTestAccess)
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
     itemForItemIdentifier:(NSString *)itemIdentifier
 willBeInsertedIntoToolbar:(BOOL)willInsert;
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-playbutton-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];

  /* A film for the viewer to play. */
  VEClip *clip = [VEClip titleClipWithText: @"Play me" durationSeconds: 4.0];
  [document.project.timeline appendClipsToMain: @[ clip ]];
  [clip release];

  MainWindowController *window = document.mainWindowController;
  ViewerController *viewer = document.viewerController;
  NSToolbarItem *play = [window toolbar: nil
                   itemForItemIdentifier: @"Play"
               willBeInsertedIntoToolbar: YES];
  [document.timelineController syncEngineWithTimeline];
  [viewer showTimelineAtTime: 0.0];

  PASS_EQUAL(play.label, @"Play", "the item says Play while stopped");

  [viewer togglePlayPause: nil];
  PASS([viewer isPlaying], "the viewer's own button starts playback");
  PASS_EQUAL(play.label, @"Pause", "and the toolbar item follows it");

  [viewer togglePlayPause: nil];
  PASS(![viewer isPlaying], "the viewer's own button stops it again");
  PASS_EQUAL(play.label, @"Play", "and the toolbar item says Play again");

  [viewer shutdown];
  [document close];
  [arp release];
  return 0;
}
