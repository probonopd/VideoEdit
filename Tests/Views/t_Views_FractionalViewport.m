/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Under a fractional scale factor the timeline's clip view comes out a
 * fraction of a point shorter than the rows it was sized for. The timeline
 * must then take the clip view's height instead of scrolling for that
 * fraction; a clip view that is really too short still scrolls. Needs
 * DISPLAY: the view sits in a real window. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimelineView.h"
#import "VETimelineLayout.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEClip.h"

/* Resizes the scroll view so that its clip view is `shortfall` points
 * shorter than the timeline's rows, and returns the timeline's height. */
static CGFloat heightWithShortfall(NSScrollView *scrollView,
                                   VETimelineView *view, CGFloat shortfall)
{
  NSSize content = [view.layout contentSizeForDuration: view.displayedDuration];
  CGFloat rows = content.height + view.layout.rulerHeight;
  CGFloat chrome = NSHeight([scrollView frame])
    - NSHeight([[scrollView contentView] frame]);
  [scrollView setFrameSize: NSMakeSize(NSWidth([scrollView frame]),
                                       rows - shortfall + chrome)];
  return NSHeight([view frame]);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEProject *project = [[VEProject new] autorelease];
  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.sourceOut = 20.0;
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];

  NSWindow *window =
    [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 400)
                                styleMask: NSBorderlessWindowMask
                                  backing: NSBackingStoreBuffered
                                    defer: YES];
  NSScrollView *scrollView =
    [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)];
  [scrollView setHasHorizontalScroller: YES];
  [scrollView setHasVerticalScroller: YES];
  [scrollView setAutohidesScrollers: YES];
  VETimelineView *view =
    [[VETimelineView alloc] initWithFrame: NSMakeRect(0, 0, 3000, 400)];
  [scrollView setDocumentView: view];
  [window setContentView: scrollView];
  view.project = project;

  CGFloat height = heightWithShortfall(scrollView, view, 0.27);
  CGFloat visible = NSHeight([[scrollView contentView] frame]);
  PASS(height <= visible + 0.001,
       "a clip view 0.27 pt short of the rows gets no taller timeline"
       " (%.3f in %.3f)", height, visible);

  height = heightWithShortfall(scrollView, view, 20.0);
  visible = NSHeight([[scrollView contentView] frame]);
  PASS(height > visible + 10.0,
       "a clip view 20 pt short of the rows still scrolls (%.3f in %.3f)",
       height, visible);

  [view release];
  [scrollView release];
  [window release];
  [arp release];
  return 0;
}
