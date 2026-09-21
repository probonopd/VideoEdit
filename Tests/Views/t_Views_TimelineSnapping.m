/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The menu checkmark and the Snap toolbar icon observe the timeline's
 * snappingEnabled property, so every way of toggling it - including the
 * bare T key handled inside the view - must be key-value observable. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimelineView.h"
#import "VETimelineLayout.h"
#import "VEClip.h"
#import "VETimelineMarker.h"
#import "VETimeline.h"
#import "VEProject.h"

@interface SnapObserver : NSObject
{
@public
  NSUInteger changes;
}
@end

@implementation SnapObserver
- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context
{
  (void)keyPath;
  (void)object;
  (void)change;
  (void)context;
  changes++;
}
@end

@interface SnapDelegate : NSObject <VETimelineViewDelegate>
{
@public
  NSUInteger notified;
}
@end

@implementation SnapDelegate
- (void)timelineViewDidChangeSnapping:(id)view
{
  (void)view;
  notified++;
}
@end

static NSEvent *KeyEvent(NSString *chars)
{
  return [NSEvent keyEventWithType: NSKeyDown
                          location: NSZeroPoint
                     modifierFlags: 0
                         timestamp: 0
                      windowNumber: 0
                           context: nil
                        characters: chars
       charactersIgnoringModifiers: chars
                         isARepeat: NO
                           keyCode: 0];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VETimelineView *view =
    [[VETimelineView alloc] initWithFrame: NSMakeRect(0, 0, 400, 200)];
  SnapObserver *observer = [SnapObserver new];
  SnapDelegate *delegate = [SnapDelegate new];
  view.delegate = delegate;
  [view addObserver: observer
         forKeyPath: @"snappingEnabled"
            options: 0
            context: NULL];

  PASS([view isSnappingEnabled], "snapping starts enabled");

  /* --- bare T key --- */
  {
    [view keyDown: KeyEvent(@"t")];
    PASS(![view isSnappingEnabled], "T turns snapping off");
    PASS(observer->changes == 1, "T toggle is key-value observable");
    PASS(delegate->notified == 1, "T toggle still informs the delegate");

    [view keyDown: KeyEvent(@"T")];
    PASS([view isSnappingEnabled], "Shift-T turns snapping back on");
    PASS(observer->changes == 2, "second T toggle is observable too");
    PASS(delegate->notified == 2, "second T toggle informs the delegate");
  }

  /* --- programmatic setter (menu and toolbar path) --- */
  {
    view.snappingEnabled = NO;
    PASS(![view isSnappingEnabled], "setter turns snapping off");
    PASS(observer->changes == 3, "setter change is key-value observable");
  }

  /* --- what the edges snap to --- */
  {
    VEProject *project = [[VEProject new] autorelease];
    VEClip *clip = [VEClip clipWithAssetID: @"asset"];
    clip.sourceOut = 4.0;
    [project.timeline appendClipsToMain: @[ clip ]];
    [clip release];
    VETimelineMarker *marker =
      [VETimelineMarker markerWithTime: 7.0 label: @"Chorus" color: nil];
    [project.timeline addMarker: marker];

    view.project = project;
    view.snappingEnabled = YES;
    view.playheadTime = 0.0;

    double tolerance = [view.layout snapToleranceSeconds];
    PASS(fabs([view snappedTime: 4.0 + tolerance * 0.4 excluding: @[]] - 4.0)
           < 1e-9,
         "a clip edge is snapped to");
    PASS(fabs([view snappedTime: 7.0 - tolerance * 0.4 excluding: @[]] - 7.0)
           < 1e-9,
         "and so is a marker, which is what markers are for");
    PASS(fabs([view snappedTime: 20.0 excluding: @[]] - 20.0) < 1e-9,
         "a time far from anything stays where it is");
  }

  [view removeObserver: observer forKeyPath: @"snappingEnabled"];
  view.delegate = nil;
  [view release];
  [observer release];
  [delegate release];
  [arp release];
  return 0;
}
