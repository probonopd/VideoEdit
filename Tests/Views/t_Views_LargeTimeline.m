/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* An hour of film with 500 clips has to stay fluid to work with: what
 * happens on every mouse move or every step of the playhead may take a
 * fraction of the time between two pictures of the screen, an edit at most
 * a moment. The limits are far above what is measured here, so only a
 * change of the order of magnitude fails. Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#include <time.h>
#import "VETimelineView.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VETransitionModel.h"
#import "VEEditingCommands.h"

/* Remembers how much of it was drawn. */
@interface WatchedTimeline : VETimelineView
{
@public
  CGFloat drawnWidth;
}
@end

@implementation WatchedTimeline

- (void)drawRect:(NSRect)dirtyRect
{
  drawnWidth = MAX(drawnWidth, NSWidth(dirtyRect));
  [super drawRect: dirtyRect];
}

@end

/* Processor time, so that other programs at work do not count. */
static double Milliseconds(int times, void (^block)(void))
{
  clock_t start = clock();
  for (int i = 0; i < times; i++)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      block();
      [pool release];
    }
  return (double)(clock() - start) * 1000.0 / CLOCKS_PER_SEC / times;
}

static NSEvent *Mouse(NSEventType type, VETimelineView *view, NSPoint p)
{
  return [NSEvent mouseEventWithType: type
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
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = @"beach.mp4";
  asset.durationSeconds = 60.0;
  [project addAsset: asset];
  NSMutableArray *clips = [NSMutableArray array];
  for (int i = 0; i < 500; i++)
    {
      VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
      clip.sourceIn = 5.0;
      clip.sourceOut = 12.2;
      clip.transitionOut = [[VETransitionModel
        transitionWithID: VETransitionDissolve
         durationSeconds: 0.5] autorelease];
      [clips addObject: clip];
    }
  [project.timeline appendClipsToMain: clips];

  NSWindow *window =
    [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1200, 300)
                                styleMask: NSBorderlessWindowMask
                                  backing: NSBackingStoreBuffered
                                    defer: NO];
  NSScrollView *scroll =
    [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 1200, 300)];
  [scroll setHasHorizontalScroller: YES];
  WatchedTimeline *view =
    [[WatchedTimeline alloc] initWithFrame: NSMakeRect(0, 0, 1200, 300)];
  [scroll setDocumentView: view];
  [window setContentView: scroll];
  view.project = project;
  [view reloadData];
  [window orderFront: nil];

  /* The first time fonts are looked up. */
  [window display];
  double took = Milliseconds(10, ^{
    [view setNeedsDisplay: YES];
    [window display];
  });
  PASS(took < 50.0, "the timeline is drawn in time (%.1f ms)", took);

  /* While the film plays the playhead moves with every picture. */
  view.playheadTime = 1.0;
  [window display];
  view->drawnWidth = 0.0;
  __block double playing = 1.0;
  took = Milliseconds(20, ^{
    playing += 0.04;
    view.playheadTime = playing;
    [window displayIfNeeded];
  });
  PASS(view->drawnWidth > 0.0 && view->drawnWidth < 40.0 && took < 15.0,
       "only the strip around the playhead is drawn again (%g wide, %.1f ms)",
       view->drawnWidth, took);

  [view zoomToFit];
  took = Milliseconds(10, ^{
    [view setNeedsDisplay: YES];
    [window display];
  });
  PASS(took < 150.0, "also with the whole film in sight (%.1f ms)", took);

  VEClip *clip = clips[250];
  NSRect rect = [view.layout clipRectForClip: clip
                                     inTrack: project.timeline.mainTrack];
  __block NSPoint p = NSMakePoint(NSMidX(rect), NSMidY(rect));
  [view mouseDown: Mouse(NSLeftMouseDown, view, p)];
  took = Milliseconds(20, ^{
    p.x += 4.0;
    [view mouseDragged: Mouse(NSLeftMouseDragged, view, p)];
  });
  PASS(took < 10.0, "a clip follows the pointer (%.2f ms)", took);
  [view cancelOperation: nil];

  __block double at = clip.timelineStart + 0.5;
  took = Milliseconds(20, ^{
    VETrimClipCommand *trim = [[[VETrimClipCommand alloc]
      initWithTimeline: project.timeline
                clipID: clip.uniqueID
                  edge: VETrimEdgeLeft
        toBoundaryTime: at] autorelease];
    if (![trim execute])
      [NSException raise: NSGenericException format: @"not trimmed"];
    [trim undo];
    [trim redo];
    [trim undo];
  });
  PASS(took < 200.0, "a trim, its undo and redo take a moment (%.1f ms)", took);

  took = Milliseconds(5, ^{ [view reloadData]; });
  PASS(took < 50.0, "and the view takes the change over (%.1f ms)", took);

  took = Milliseconds(5, ^{
    [view selectAllClips];
    [view reloadData];
    [view selectedClips];
  });
  PASS(took < 100.0, "with all clips selected as well (%.1f ms)", took);

  [arp release];
  return 0;
}
