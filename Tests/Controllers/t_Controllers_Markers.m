/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Markers reach the project through the command stack, so every marker
 * edit can be undone, and the playhead can be sent from marker to marker
 * and to the edit points of the storyline (SPEC 9, SPEC 42). */

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "TimelineController.h"
#import "MainWindowController.h"
#import "VETimelineView.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VERecoveryStore.h"
#import "VETextPrompt.h"
#include <unistd.h>

#define PASS_NEAR(v, want, desc) \
  do { double v_ = (v), w_ = (want); \
       PASS((v_ > w_ - 1e-6) && (v_ < w_ + 1e-6), \
            "%s (got %.3f want %.3f)", desc, v_, w_); } while (0)

/* What the user answers to the question for a name; nil is Cancel. */
static NSString *answer = nil;
static BOOL asked = NO;

static NSString *answered(id self, SEL cmd, NSString *title, NSString *label,
                          NSString *text,
                          NSString *toolTip)
{
  asked = YES;
  return answer;
}

/* The question waits until the menu or key that asks it is done. */
static void waitForQuestion(void)
{
  asked = NO;
  for (int i = 0; i < 100 && !asked; i++)
    [[NSRunLoop currentRunLoop] runUntilDate:
      [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-markers-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];
  TimelineController *controller = document.timelineController;
  /* The controller adopts the timeline's delegate protocol privately. */
  id <VETimelineViewDelegate> timelineDelegate =
    (id <VETimelineViewDelegate>) controller;
  VETimeline *timeline = document.project.timeline;

  for (int i = 0; i < 3; i++)
    {
      VEClip *clip = [VEClip clipWithAssetID: @"asset"];
      clip.sourceOut = 5.0;
      [timeline appendClipsToMain: @[ clip ]];
      [clip release];
    }

  /* --- adding, renaming, moving and removing --- */
  [controller setPlayheadTime: 7.0];
  [controller addMarkerAtPlayhead: nil];
  PASS([timeline.markers count] == 1, "Add Marker puts one at the playhead");
  VETimelineMarker *marker = timeline.markers[0];
  PASS_NEAR(marker.time, 7.0, "at the playhead time");

  [controller timelineView: [controller timelineView]
   requestRenameMarkerWithID: marker.uniqueID
                       label: @"Cut here"];
  PASS_EQUAL([timeline markerWithID: marker.uniqueID].label, @"Cut here",
             "renaming a marker works");

  [timelineDelegate timelineView: [controller timelineView]
         requestMoveMarkerWithID: marker.uniqueID
                          toTime: 3.0];
  PASS_NEAR([timeline markerWithID: marker.uniqueID].time, 3.0,
            "a marker can be moved");

  [document.commandStack undo];
  PASS_NEAR([timeline markerWithID: marker.uniqueID].time, 7.0,
            "undo moves it back");
  [document.commandStack undo];
  PASS_EQUAL([timeline markerWithID: marker.uniqueID].label, @"",
             "undo takes the label back");

  [timelineDelegate timelineView: [controller timelineView]
       requestRemoveMarkerWithID: marker.uniqueID];
  PASS([timeline.markers count] == 0, "a marker can be removed");
  [document.commandStack undo];
  PASS([timeline.markers count] == 1, "and comes back on undo");

  /* --- a marker with a name is one step --- */
  method_setImplementation(
    class_getClassMethod([VETextPrompt class],
                         @selector(runWithTitle:label:text:toolTip:button:)), (IMP)answered);
  answer = @"Chorus";
  [timelineDelegate timelineView: [controller timelineView]
          requestAddMarkerAtTime: 9.0];
  waitForQuestion();
  PASS([timeline.markers count] == 2
       && [[[timeline markerAtTime: 9.0] label] isEqual: @"Chorus"],
       "a marker is made with its name");
  [document.commandStack undo];
  PASS([timeline.markers count] == 1, "and one undo takes it back");
  answer = nil;
  [timelineDelegate timelineView: [controller timelineView]
          requestAddMarkerAtTime: 9.0];
  waitForQuestion();
  PASS([timeline.markers count] == 1, "none is made after Cancel");

  /* --- jumping from marker to marker --- */
  [controller setPlayheadTime: 12.0];
  [controller addMarkerAtPlayhead: nil];
  [controller setPlayheadTime: 0.0];
  [controller goToNextMarker: nil];
  PASS_NEAR([controller playheadTime], 7.0, "the next marker is found");
  [controller goToNextMarker: nil];
  PASS_NEAR([controller playheadTime], 12.0, "and the one after it");
  [controller goToNextMarker: nil];
  PASS_NEAR([controller playheadTime], 12.0,
            "the playhead stays at the last marker");
  [controller goToPreviousMarker: nil];
  PASS_NEAR([controller playheadTime], 7.0, "the previous marker is found");

  /* --- jumping from edit to edit --- */
  [controller setPlayheadTime: 0.0];
  [controller goToNextEdit: nil];
  PASS_NEAR([controller playheadTime], 5.0, "the next edit is the first cut");
  [controller goToNextEdit: nil];
  PASS_NEAR([controller playheadTime], 10.0, "then the second cut");
  [controller goToEnd: nil];
  PASS_NEAR([controller playheadTime], 15.0, "End goes to the project end");
  [controller goToPreviousEdit: nil];
  PASS_NEAR([controller playheadTime], 10.0, "and back to the cut before it");
  [controller goToStart: nil];
  PASS_NEAR([controller playheadTime], 0.0, "Home goes to the start");

  [[NSFileManager defaultManager] removeItemAtPath:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-markers-%d", (int)getpid()]]
                                             error: NULL];
  PASS_RUNS([document close], "the project closes");
  [arp release];
  return 0;
}
