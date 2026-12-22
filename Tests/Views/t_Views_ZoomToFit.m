/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Zoom to Fit All shows all of the film: the track names at the left take
 * room of their own, and a film whose first clip starts late is no shorter
 * for it. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VEClip.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETimelineLayout.h"
#import "VETimelineView.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEProject *project = [[VEProject alloc] init];
  VETimeline *timeline = project.timeline;
  VEClip *title = [[VEClip titleClipWithText: @"T" durationSeconds: 60.0]
                    autorelease];
  title.timelineStart = 30.0;
  [[timeline trackForKind: VETrackKindTitles] addClip: title];

  NSScrollView *scroll =
    [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 900, 300)];
  VETimelineView *view =
    [[VETimelineView alloc] initWithFrame: NSMakeRect(0, 0, 900, 300)];
  [scroll setDocumentView: view];
  view.project = project;
  [view reloadData];
  CGFloat width = NSWidth([[scroll contentView] frame]);

  [view zoomToFitAll];
  CGFloat end = [view.layout xForTime: 90.0];
  PASS(end < width && end > width * 0.95,
       "the film ends just before the edge (%g of %g)", end, width);

  [view release];
  [scroll release];
  [project release];
  [arp release];
  return 0;
}
