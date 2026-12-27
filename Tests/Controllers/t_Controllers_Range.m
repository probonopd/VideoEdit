/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* I and O mark a range of the film, or of the media in the viewer. Ripple
 * Delete Range and Lift Range take it out of all tracks in one step. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MainWindowController.h"
#import "MainWindowController+Validation.h"
#import "TimelineController.h"
#import "TimelineController+Range.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VideoDocument.h"
#import "ViewerController.h"
#include <unistd.h>

static VETimelineView *view;

static void Press(NSString *key)
{
  [view keyDown: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint
    modifierFlags: 0 timestamp: 0 windowNumber: 0 context: nil
       characters: key charactersIgnoringModifiers: key isARepeat: NO
          keyCode: 0]];
}

static NSPoint OnRuler(double time)
{
  return NSMakePoint([view.layout xForTime: time], NSMinY([view rulerRect]) + 8.0);
}

static NSMenu *RulerMenuAt(double time)
{
  return [view menuForEvent:
    [NSEvent mouseEventWithType: NSRightMouseDown
                       location: [view convertPoint: OnRuler(time) toView: nil]
                  modifierFlags: 0 timestamp: 0
                   windowNumber: [[view window] windowNumber]
                        context: nil eventNumber: 0 clickCount: 1
                       pressure: 1.0]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-range-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];
  TimelineController *controller = document.timelineController;
  MainWindowController *window = document.mainWindowController;
  VETimeline *timeline = document.project.timeline;
  view = [controller timelineView];
  [[view window] orderFront: nil];

  PASS([window reasonAgainstAction: @selector(markIn:) tag: 0] != nil,
       "an empty film has no points");
  for (int i = 0; i < 2; i++)
    [timeline appendClipsToMain: @[
      [[VEClip titleClipWithText: @"Card" durationSeconds: 5.0]
        autorelease] ]];
  VEClip *title = [[VEClip titleClipWithText: @"Over" durationSeconds: 8.0]
    autorelease];
  title.timelineStart = 1.0;
  [[timeline trackForKind: VETrackKindTitles] addClip: title];
  [controller refreshAfterModelChange: nil];

  PASS([view markedRange] == nil
       && [window reasonAgainstAction: @selector(rippleDeleteRange:) tag: 0]
            != nil
       && [window reasonAgainstAction: @selector(clearInAndOut:) tag: 0] != nil,
       "without points there is no range");
  view.playheadTime = 4.0;
  Press(@"i");
  PASS(view.inPoint == 4.0 && [[view markedRange] endTime] == 10.0,
       "I sets the In point; the range goes on to the end of the film");
  view.playheadTime = 6.0;
  Press(@"o");
  PASS(view.outPoint == 6.0 && [view markedRange].startTime == 4.0
       && [[view markedRange] endTime] == 6.0, "O sets the Out point");
  Press(@"o");
  PASS(isnan(view.outPoint), "again at the same place takes it away");
  view.playheadTime = 2.0;
  Press(@"O");
  PASS(view.outPoint == 2.0 && isnan(view.inPoint),
       "an end before the beginning starts another range");
  view.inPoint = 4.0;
  view.outPoint = 6.0;
  [view display];
  PASS([window reasonAgainstAction: @selector(rippleDeleteRange:) tag: 0]
         == nil
       && [window reasonAgainstAction: @selector(liftRange:) tag: 0] == nil,
       "a range can be taken out");
  NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: @"x"
    action: @selector(liftRange:) keyEquivalent: @""] autorelease];
  PASS([window validateMenuItem: item] && [[item toolTip] length] > 0,
       "its menu item says what it does");
  PASS([RulerMenuAt(5.0) indexOfItemWithTarget: nil
                             andAction: @selector(liftRange:)] >= 0
       && [RulerMenuAt(8.0) indexOfItemWithTarget: nil
                                andAction: @selector(liftRange:)] < 0,
       "the menu of the ruler has it in the range only");
  PASS([[view view: view stringForToolTip: 0 point: OnRuler(5.0)
          userData: NULL] length] > 0, "where a tooltip explains it");

  [controller liftRange: nil];
  NSArray<VEClip *> *clips = timeline.mainTrack.clips;
  PASS([clips count] == 3 && [clips[1] isGap]
       && fabs([timeline totalDuration] - 10.0) < 1e-6,
       "Lift Range leaves a gap");
  PASS([view markedRange] == nil && [controller playheadTime] == 4.0,
       "the points go, the playhead is where the range was");
  [document.commandStack undo];
  [controller refreshAfterModelChange: nil];
  PASS([timeline.mainTrack.clips count] == 2, "one undo brings all back");

  view.inPoint = 4.0;
  view.outPoint = 6.0;
  [controller rippleDeleteRange: nil];
  PASS([timeline.mainTrack.clips count] == 2
       && fabs([timeline totalDuration] - 8.0) < 1e-6,
       "Ripple Delete Range closes the gap");
  PASS([[timeline trackForKind: VETrackKindTitles].clips count] == 2,
       "on the other tracks too");
  [document.commandStack undo];
  [controller refreshAfterModelChange: nil];
  PASS([[timeline allClips] count] == 3, "in one step as well");

  view.inPoint = 1.0;
  [controller clearInAndOut: nil];
  PASS(isnan(view.inPoint) && isnan(view.outPoint),
       "the points can be cleared");

  /* Media in the viewer has its own. */
  ViewerController *viewer = document.viewerController;
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = @"tone.wav";
  asset.fileURL = [NSURL fileURLWithPath: @"/nonexistent/tone.wav"];
  asset.mediaType = VEMediaTypeAudio;
  asset.durationSeconds = 5.0;
  [document.project addAsset: asset];
  [viewer showAsset: asset];
  PASS([viewer showsAsset], "media is shown");
  [controller markIn: nil];
  PASS([viewer hasInOrOutPoint] && isnan(view.inPoint),
       "then the points are those of the media");
  [controller clearInAndOut: nil];
  PASS(![viewer hasInOrOutPoint], "and are cleared there");

  [document close];
  [document release];
  [arp release];
  return 0;
}
