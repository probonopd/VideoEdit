/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* While the film has subtitles the timeline shows them in a slim row below
 * the ruler. A click selects one, Delete takes it out, a double click opens
 * it to be changed. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MainWindowController.h"
#import "MainWindowController+Validation.h"
#import "TimelineController.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VESubtitle.h"
#import "VESubtitlePanel.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VideoDocument.h"
#include <unistd.h>

static NSEvent *mouse(VETimelineView *view, NSPoint p, NSInteger clicks)
{
  return [NSEvent mouseEventWithType: NSLeftMouseDown
                            location: [view convertPoint: p toView: nil]
                       modifierFlags: 0
                           timestamp: 0
                        windowNumber: [[view window] windowNumber]
                             context: nil
                         eventNumber: 0
                          clickCount: clicks
                            pressure: 1.0];
}

static VideoDocument *newDocument(int number)
{
  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-subrow-%d-%d", (int)getpid(), number]]];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];
  return document;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = newDocument(0);
  VideoDocument *other = newDocument(1);
  VEProject *project = document.project;
  VETimelineView *view = [document.timelineController timelineView];
  VESubtitlePanel *panel = [VESubtitlePanel sharedPanel];
  [[view window] orderFront: nil];
  VEClip *title = [[VEClip titleClipWithText: @"Title" durationSeconds: 9.0]
    autorelease];
  [[project.timeline trackForKind: VETrackKindTitles] addClip: title];
  [document.timelineController refreshAfterModelChange: nil];

  CGFloat without = [view.layout contentHeight];
  PASS(NSHeight([view subtitleRow]) == 0.0, "no subtitles, no row");
  [panel setDocument: document];
  [panel addSubtitleAtTime: 1.0];
  [panel setText: @"Good\nevening" forSubtitleAtIndex: 0];
  [panel addSubtitleAtTime: 5.0];
  NSRect row = [view subtitleRow];
  PASS(NSHeight(row) >= 16.0 && NSHeight(row) <= 24.0
       && [view.layout contentHeight] > without,
       "with them there is a slim one (%g)", NSHeight(row));
  PASS(NSMinY(row) == NSMaxY([view rulerRect])
       && NSMaxY(row) <= [view rowsTop], "below the ruler, above the tracks");
  NSArray<VESubtitle *> *subtitles = project.subtitles;
  NSRect first = [view rectForSubtitle: subtitles[0]];
  PASS(fabs(NSMinX(first) - [view.layout xForTime: 1.0]) < 0.01
       && fabs(NSMaxX(first) - [view.layout xForTime: 3.0]) < 0.01,
       "a subtitle is as long as it is shown");
  NSPoint inFirst = NSMakePoint(NSMidX(first), NSMidY(first));
  PASS([view subtitleAtPoint: inFirst] == subtitles[0], "and found there");
  PASS_EQUAL([view view: view stringForToolTip: 0 point: inFirst
                userData: NULL], @"Good\nevening", "its tooltip is all of it");
  [view display];

  /* A click. */
  view.selectedClipIDs = @[ title.uniqueID ];
  [view mouseDown: mouse(view, inFirst, 1)];
  PASS_EQUAL(view.selectedSubtitleID, [subtitles[0] uniqueID],
             "a click selects it");
  PASS([view.selectedClipIDs count] == 0, "and no clip");
  PASS(![[panel window] isVisible], "without opening anything");
  PASS([document.mainWindowController
         reasonAgainstAction: @selector(delete:) tag: 0] == nil,
       "Delete can be chosen");
  [document.mainWindowController deleteSelected: nil];
  PASS([project.subtitles count] == 1 && [[project.timeline allClips] count] == 1,
       "and takes the subtitle out, not the clip");
  PASS(view.selectedSubtitleID == nil, "nothing is selected then");
  [document.commandStack undo];
  [document.timelineController refreshAfterModelChange: nil];
  PASS([project.subtitles count] == 2, "undo brings it back");

  /* A double click. */
  subtitles = project.subtitles;
  NSRect second = [view rectForSubtitle: subtitles[1]];
  NSPoint inSecond = NSMakePoint(NSMidX(second), NSMidY(second));
  [panel setDocument: other];
  [view mouseDown: mouse(view, inSecond, 1)];
  [view mouseDown: mouse(view, inSecond, 2)];
  PASS([[panel window] isVisible] && panel.document == document,
       "a double click opens the subtitles of this film");
  NSTableView *list = nil;
  for (NSView *sub in [[[panel window] contentView] subviews])
    if ([sub isKindOfClass: [NSScrollView class]])
      list = [(NSScrollView *)sub documentView];
  PASS([list selectedRow] == 1, "with this one chosen (%ld)",
       (long)[list selectedRow]);

  /* Beside it, and a clip. */
  [view mouseDown: mouse(view, NSMakePoint(NSMaxX(second) + 50.0,
                                           NSMidY(second)), 1)];
  PASS(view.selectedSubtitleID == nil, "a click beside it deselects it");
  [view mouseDown: mouse(view, inSecond, 1)];
  view.selectedClipIDs = @[ title.uniqueID ];
  PASS(view.selectedSubtitleID == nil, "so does selecting a clip");

  NSMenu *menu = [view menuForEvent: mouse(view, inSecond, 1)];
  PASS([menu numberOfItems] == 2 && view.selectedSubtitleID != nil,
       "its menu opens or removes it");

  [document close];
  [document release];
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: 0.2]];
  PASS(panel.document == nil && ![[panel window] isVisible],
       "the window of the subtitles goes with the film");

  [other close];
  [arp release];
  return 0;
}
