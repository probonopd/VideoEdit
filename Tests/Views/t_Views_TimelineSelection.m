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
  PASS([view.selectedClipIDs count] == 0, "clicking empty space deselects");
  PASS(delegate->changes == 1, "and tells the delegate the selection changed");

  [view mouseDown: clickInView(view, empty)];
  [view mouseUp: clickInView(view, empty)];
  PASS(delegate->changes == 1,
       "an empty click without a selection is no change");

  view.delegate = nil;
  [delegate release];
  [arp release];
  return 0;
}
