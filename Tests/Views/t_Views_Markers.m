/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Markers are placed on the timeline's ruler: they can be hit there,
 * clicking one selects it, dragging it asks for it to be moved and
 * double-clicking asks for it to be renamed. Needs DISPLAY: the view sits
 * in a real window. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimelineView.h"
#import "VETimelineLayout.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VEClip.h"

@interface MarkerDelegate : NSObject <VETimelineViewDelegate>
{
@public
  NSString *renamed;
  NSString *moved;
  double movedTo;
  double addedAt;
  NSUInteger selectionChanges;
}
@end

@implementation MarkerDelegate
- (void)timelineViewDidChangeSelection:(id)view
{
  (void)view;
  selectionChanges++;
}
- (void)timelineView:(id)view requestRenameMarkerWithID:(NSString *)markerID
{
  (void)view;
  renamed = markerID;
}
- (void)timelineView:(id)view
    requestMoveMarkerWithID:(NSString *)markerID
                     toTime:(double)time
{
  (void)view;
  moved = markerID;
  movedTo = time;
}
- (void)timelineView:(id)view requestAddMarkerAtTime:(double)time
{
  (void)view;
  addedAt = time;
}
@end

static NSEvent *mouseEvent(VETimelineView *view, NSPoint p, NSEventType type,
                           NSInteger clicks)
{
  return [NSEvent mouseEventWithType: type
                            location: [view convertPoint: p toView: nil]
                       modifierFlags: 0
                           timestamp: 0
                        windowNumber: [[view window] windowNumber]
                             context: nil
                         eventNumber: 0
                          clickCount: clicks
                            pressure: 1.0];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEProject *project = [[VEProject new] autorelease];
  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.sourceOut = 20.0;
  [project.timeline appendClipsToMain: @[ clip ]];
  VETimelineMarker *marker =
    [VETimelineMarker markerWithTime: 5.0 label: @"Chorus" color: nil];
  [project.timeline addMarker: marker];

  NSWindow *window =
    [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 300)
                                styleMask: NSBorderlessWindowMask
                                  backing: NSBackingStoreBuffered
                                    defer: YES];
  VETimelineView *view =
    [[VETimelineView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)];
  [window setContentView: view];
  view.project = project;
  MarkerDelegate *delegate = [MarkerDelegate new];
  view.delegate = delegate;

  CGFloat rulerY = [view.layout trackAreaHeight] + 4;
  NSPoint onMarker = NSMakePoint([view.layout xForTime: 5.0], rulerY);
  NSPoint besideMarker = NSMakePoint([view.layout xForTime: 15.0], rulerY);

  PASS_EQUAL([view markerIDAtPoint: onMarker], marker.uniqueID,
             "the marker is found where it is drawn");
  PASS([view markerIDAtPoint: besideMarker] == nil,
       "empty ruler space holds no marker");

  [view mouseDown: mouseEvent(view, onMarker, NSLeftMouseDown, 1)];
  [view mouseUp: mouseEvent(view, onMarker, NSLeftMouseUp, 1)];
  PASS_EQUAL(view.selectedMarkerID, marker.uniqueID,
             "clicking a marker selects it");

  [view mouseDown: mouseEvent(view, onMarker, NSLeftMouseDown, 2)];
  [view mouseUp: mouseEvent(view, onMarker, NSLeftMouseUp, 2)];
  PASS_EQUAL(delegate->renamed, marker.uniqueID,
             "double-clicking a marker asks for its name");

  /* Dragging the marker asks for it to be moved, and only on mouse up, so
   * that one drag is one undo step. */
  [view mouseDown: mouseEvent(view, onMarker, NSLeftMouseDown, 1)];
  [view mouseDragged: mouseEvent(view, besideMarker, NSLeftMouseDragged, 1)];
  PASS(delegate->moved == nil, "nothing is committed while dragging");
  [view mouseUp: mouseEvent(view, besideMarker, NSLeftMouseUp, 1)];
  PASS_EQUAL(delegate->moved, marker.uniqueID, "the drag moves the marker");
  PASS(delegate->movedTo > 14.0 && delegate->movedTo < 16.0,
       "to where it was dropped (%.2f)", delegate->movedTo);

  /* A click on empty ruler space moves the playhead as before, and clears
   * the marker selection. */
  [view mouseDown: mouseEvent(view, besideMarker, NSLeftMouseDown, 1)];
  [view mouseUp: mouseEvent(view, besideMarker, NSLeftMouseUp, 1)];
  PASS(view.selectedMarkerID == nil,
       "clicking empty ruler space deselects the marker");
  PASS(view.playheadTime > 14.0 && view.playheadTime < 16.0,
       "and moves the playhead there (%.2f)", view.playheadTime);

  /* Drawing with a marker present must work in both variants. */
  view.selectedMarkerID = marker.uniqueID;
  PASS_RUNS([view displayIfNeeded], "the timeline draws with a marker");

  view.delegate = nil;
  [delegate release];
  [arp release];
  return 0;
}
