/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A menu item that stays grey although its command applies is an action
 * the user cannot reach at all, so the rules that enable them are checked
 * here: what needs a selection, what needs one clip, what needs two. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "MainWindowController.h"
#import "TimelineController.h"
#import "VETimelineView.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VERecoveryStore.h"
#include <unistd.h>

static NSMenuItem *itemFor(SEL action)
{
  NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: @"x"
                                                action: action
                                         keyEquivalent: @""];
  return [item autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-validate-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];

  MainWindowController *window = document.mainWindowController;
  VETimelineView *timelineView = [document.timelineController timelineView];
  VETimeline *timeline = document.project.timeline;

  NSMutableArray<NSString *> *ids = [NSMutableArray array];
  for (int i = 0; i < 2; i++)
    {
      VEClip *clip = [VEClip clipWithAssetID: @"asset"];
      clip.sourceOut = 4.0 + i;
      [timeline appendClipsToMain: @[ clip ]];
      [ids addObject: clip.uniqueID];
      [clip release];
    }
  [timelineView reloadData];

  timelineView.selectedClipIDs = @[];
  PASS(![window validateMenuItem: itemFor(@selector(rippleDeleteSelected:))],
       "Ripple Delete needs a clip");
  PASS(![window validateMenuItem: itemFor(@selector(replaceMedia:))],
       "Replace Media needs a clip");
  PASS(![window validateMenuItem: itemFor(@selector(matchDurations:))],
       "Match Durations needs clips");

  timelineView.selectedClipIDs = @[ ids[0] ];
  PASS([window validateMenuItem: itemFor(@selector(rippleDeleteSelected:))],
       "one clip in the storyline can be ripple deleted");
  PASS([window validateMenuItem: itemFor(@selector(replaceMedia:))],
       "and its media can be replaced");
  PASS([window validateMenuItem: itemFor(@selector(zoomToSelection:))],
       "and zoomed to");

  timelineView.selectedClipIDs = ids;
  PASS([window validateMenuItem: itemFor(@selector(matchDurations:))],
       "two clips can be given the same duration");

  /* A title clip has no media to replace. */
  VEClip *title = [VEClip titleClipWithText: @"T" durationSeconds: 2.0];
  [[timeline trackForKind: VETrackKindTitles] addClip: title];
  timelineView.selectedClipIDs = @[ title.uniqueID ];
  PASS(![window validateMenuItem: itemFor(@selector(replaceMedia:))],
       "a title has no media to replace");
  PASS(![window validateMenuItem: itemFor(@selector(rippleDeleteSelected:))],
       "and is not in the storyline, so nothing ripples");
  [title release];

  [document close];
  [document release];
  [[NSFileManager defaultManager] removeItemAtPath:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-validate-%d", (int)getpid()]] error: NULL];
  [arp release];
  return 0;
}
