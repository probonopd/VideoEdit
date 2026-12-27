/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* While the edge of a clip is dragged, the viewer shows the picture at that
 * edge, also one that was cut off, and afterwards the playhead's again. The
 * length and the change stand beside the pointer. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "TimelineController+Trimming.h"
#import "ViewerController.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VETestFixtures.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VEViewerFrameView.h"
#include <unistd.h>

@interface VETimelineView (UnderTest)
- (NSString *)trimReadout;
@end

static NSView *frameView(NSView *view)
{
  if ([view isKindOfClass: [VEViewerFrameView class]])
    return view;
  for (NSView *sub in [view subviews])
    if (frameView(sub) != nil)
      return frameView(sub);
  return nil;
}

/* How bright the middle of the viewer's picture is, 0 to 255. The fixture
 * gets brighter by the second. */
static int brightness(VideoDocument *document)
{
  NSImage *image = [(VEViewerFrameView *)frameView(
    [document.viewerController view]) frameImage];
  NSBitmapImageRep *rep =
    [NSBitmapImageRep imageRepWithData: [image TIFFRepresentation]];
  if (rep == nil)
    return -1;
  return [rep bitmapData][[rep pixelsHigh] / 2 * [rep bytesPerRow]
    + [rep pixelsWide] / 2 * [rep samplesPerPixel]];
}

/* The same once it lies between the two, or after ten seconds as it is then:
 * how long the viewer takes to get a picture depends on the machine. Every
 * check here asks for another brightness than the one before it. */
static int brightnessBetween(VideoDocument *document, int low, int high)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 10.0];
  int seen;
  do
    {
      [[NSRunLoop currentRunLoop] runUntilDate:
        [NSDate dateWithTimeIntervalSinceNow: 0.05]];
      seen = brightness(document);
    }
  while ((seen <= low || seen >= high) && [deadline timeIntervalSinceNow] > 0.0);
  return seen;
}

static NSEvent *mouse(NSEventType type, VETimelineView *view, NSPoint p)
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

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-trim-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: VETestRampMP4()];
  asset.durationSeconds = 4.0;
  [document.project addAsset: asset];
  VETimeline *timeline = document.project.timeline;
  VEClip *clips[2];
  for (int i = 0; i < 2; i++)
    {
      clips[i] = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
      clips[i].sourceIn = 1.0;
      clips[i].sourceOut = 3.0;
    }
  [timeline appendClipsToMain: @[ clips[0], clips[1] ]];
  [document makeWindowControllers];
  TimelineController *controller = document.timelineController;
  [controller refreshAfterModelChange: nil];
  VETimelineView *view = [controller timelineView];
  view.snappingEnabled = NO;
  [[view window] orderFront: nil];
  [controller setPlayheadTime: 0.0];
  [document.viewerController showTimelineAtTime: 0.0];
  int atRest = brightnessBetween(document, 40, 90);
  PASS(atRest > 40 && atRest < 90, "a quarter bright at the playhead (%d)",
       atRest);

  CGFloat y = [view.layout yForTrack: timeline.mainTrack] + 12.0;
#define P(time) NSMakePoint([view.layout xForTime: time], y)
  /* The end of the second clip is in its media at 3 s. */
  [view mouseDown: mouse(NSLeftMouseDown, view,
    NSMakePoint([view.layout xForTime: 4.0] - 2.0, y))];
  int end = brightnessBetween(document, 170, 210);
  PASS(end > 170 && end < 210, "the picture at the end that is held (%d)", end);
  PASS_EQUAL([view trimReadout], @"2.00 s (+0.00 s)", "it is as long as it was");
  /* As when the previews of the media are ready meanwhile. */
  [controller refreshAfterModelChange: nil];
  end = brightnessBetween(document, 170, 210);
  PASS(end > 170 && end < 210, "it stays when the film is made anew (%d)", end);
  [view mouseDragged: mouse(NSLeftMouseDragged, view, P(3.0))];
  int shorter = brightnessBetween(document, 105, 145);
  PASS(shorter > 105 && shorter < 145, "one second earlier it is darker (%d)",
       shorter);
  PASS_EQUAL([view trimReadout], @"1.00 s (-1.00 s)",
             "the length and what was taken away are said");
  [view mouseDragged: mouse(NSLeftMouseDragged, view, P(5.0))];
  int longer = brightnessBetween(document, 230, 256);
  PASS(longer > 230, "what was cut off is shown as it comes back (%d)", longer);
  PASS_EQUAL([view trimReadout], @"3.00 s (+1.00 s)", "and is said");
  PASS([controller playheadTime] == 0.0, "the playhead stays");
  [view mouseUp: mouse(NSLeftMouseUp, view, P(5.0))];
  PASS(fabs([timeline totalDuration] - 5.0) < 0.05, "the clip is longer");
  int again = brightnessBetween(document, atRest - 6, atRest + 6);
  PASS(abs(again - atRest) < 6, "the viewer is back at the playhead (%d)", again);

  /* A beginning, played backwards at twice the speed. */
  clips[1].sourceOut = 3.0;
  clips[1].speed = 2.0;
  clips[1].reversed = YES;
  [timeline packMainTrack];
  [controller refreshAfterModelChange: nil];
  [view mouseDown: mouse(NSLeftMouseDown, view,
    NSMakePoint([view.layout xForTime: 2.0] + 2.0, y))];
  int back = brightnessBetween(document, 170, 210);
  PASS(back > 170 && back < 210,
       "a clip played backwards begins with its last picture (%d)", back);
  [view mouseDragged: mouse(NSLeftMouseDragged, view, P(2.5))];
  back = brightnessBetween(document, 105, 145);
  PASS(back > 105 && back < 145, "half a second is a second of it (%d)", back);
  [view cancelOperation: nil];
  again = brightnessBetween(document, atRest - 6, atRest + 6);
  PASS(abs(again - atRest) < 6, "given up, the viewer is back too (%d)", again);

  /* A title shows the film beneath it. */
  VEClip *title = [[VEClip titleClipWithText: @"" durationSeconds: 1.0]
    autorelease];
  title.timelineStart = 0.5;
  [[timeline trackForKind: VETrackKindTitles] addClip: title];
  double begins = 0.0;
  PASS([controller projectForTrimmingClip: title begins: &begins] == nil,
       "a title has no pictures of its own");
  PASS([controller projectForTrimmingClip: clips[0] begins: &begins] != nil
       && fabs(begins + 1.0) < 1e-9, "a film has, from before its beginning");

  [document close];
  [arp release];
  return 0;
}
