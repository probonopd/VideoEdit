/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Clicking empty space in the timeline deselects the clips, and whoever
 * shows the selection (the inspector) has to hear about it. Needs
 * DISPLAY: the view sits in a real window. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimelineView.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEClip.h"

@interface SelectionDelegate : NSObject <VETimelineViewDelegate>
{
@public
  NSUInteger changes;
}
@end

@implementation SelectionDelegate
- (void)timelineViewDidChangeSelection:(id)view
{
  (void)view;
  changes++;
}
@end

static NSEvent *clickInView(VETimelineView *view, NSPoint p)
{
  return [NSEvent mouseEventWithType: NSLeftMouseDown
                            location: [view convertPoint: p toView: nil]
                       modifierFlags: 0
                           timestamp: 0
                        windowNumber: [[view window] windowNumber]
                             context: nil
                         eventNumber: 0
                          clickCount: 1
                            pressure: 1.0];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEProject *project = [[VEProject new] autorelease];
  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.sourceOut = 2.0;
  [project.timeline appendClipsToMain: @[ clip ]];

  NSWindow *window =
    [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 300)
                                styleMask: NSBorderlessWindowMask
                                  backing: NSBackingStoreBuffered
                                    defer: YES];
  VETimelineView *view =
    [[VETimelineView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)];
  [window setContentView: view];
  view.project = project;
  SelectionDelegate *delegate = [SelectionDelegate new];
  view.delegate = delegate;

  /* An empty stretch of the titles row, well after the only clip. */
  VETrack *titles = [project.timeline trackForKind: VETrackKindTitles];
  NSPoint empty = NSMakePoint(400, [view.layout yForTrack: titles] + 5);

  view.selectedClipIDs = @[ clip.uniqueID ];
  [view mouseDown: clickInView(view, empty)];
  [view mouseUp: clickInView(view, empty)];
  PASS([view acceptsFirstMouse: clickInView(view, empty)],
       "the click that comes back from a panel does its work already");
  PASS([view.selectedClipIDs count] == 0, "clicking empty space deselects");
  PASS(delegate->changes == 1, "and tells the delegate the selection changed");

  [view mouseDown: clickInView(view, empty)];
  [view mouseUp: clickInView(view, empty)];
  PASS(delegate->changes == 1,
       "an empty click without a selection is no change");

  /* One of several selected clips: they stay selected while they could be
   * dragged together, but a plain click means only the one. */
  VEClip *other = [VEClip clipWithAssetID: @"asset"];
  other.sourceOut = 2.0;
  [project.timeline appendClipsToMain: @[ other ]];
  [view reloadData];
  view.selectedClipIDs = @[ clip.uniqueID, other.uniqueID ];
  NSUInteger before = delegate->changes;
  NSPoint on = NSMakePoint([view.layout xForTime: 1.0],
    [view.layout yForTrack: project.timeline.mainTrack] + 30);
  [view mouseDown: clickInView(view, on)];
  PASS([view.selectedClipIDs count] == 2, "both can still be dragged");
  [view mouseUp: clickInView(view, on)];
  PASS([view.selectedClipIDs isEqual: @[ clip.uniqueID ]]
       && delegate->changes == before + 1,
       "a click on one of several selected clips selects only that one");
  on.x = [view.layout xForTime: other.timelineStart] + 2.0;
  [view mouseDown: clickInView(view, on)];
  [view mouseUp: clickInView(view, on)];
  PASS([view.selectedClipIDs isEqual: @[ other.uniqueID ]],
       "and so does one on the edge of a clip");


  view.delegate = nil;
  [delegate release];
  [arp release];
  return 0;
}
