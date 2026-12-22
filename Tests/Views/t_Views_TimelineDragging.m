/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What dragging in the timeline asks for: a trim stops where the media
 * ends, and a clip moved a little on the storyline stays where it is.
 * Needs DISPLAY: the view sits in a real window. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimelineView.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEEditingCommands.h"

#define NEAR(a, b) (fabs((a) - (b)) < 0.03)

@interface DragDelegate : NSObject <VETimelineViewDelegate>
{
@public
  VETimeline *timeline;
  double trimTime;
}
@end

@implementation DragDelegate
- (void)timelineView:(id)view
    requestTrimClipWithID:(NSString *)clipID
                     edge:(VETrimEdge)edge
                   toTime:(double)time
{
  (void)view; (void)clipID; (void)edge;
  trimTime = time;
}
- (void)timelineView:(id)view
    requestMoveClipWithID:(NSString *)clipID
          andClipsWithIDs:(NSArray<NSString *> *)companionIDs
            toTrackWithID:(NSString *)trackID
                   atTime:(double)time
{
  (void)view;
  VEMoveClipCommand *move =
    [[[VEMoveClipCommand alloc] initWithTimeline: timeline
                                          clipID: clipID
                                   toTrackWithID: trackID
                                          atTime: time] autorelease];
  move.companionIDs = companionIDs;
  [move execute];
}
@end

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

static void Drag(VETimelineView *view, double from, double to, CGFloat y)
{
  NSPoint a = NSMakePoint([view.layout xForTime: from], y);
  NSPoint b = NSMakePoint([view.layout xForTime: to], y);
  [view mouseDown: Mouse(NSLeftMouseDown, view, a)];
  [view mouseDragged: Mouse(NSLeftMouseDragged, view,
                            NSMakePoint((a.x + b.x) / 2.0, y))];
  [view mouseDragged: Mouse(NSLeftMouseDragged, view, b)];
  [view display];
  [view mouseUp: Mouse(NSLeftMouseUp, view, b)];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEProject *project = [[VEProject new] autorelease];
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.durationSeconds = 8.0;
  [project addAsset: asset];
  VEClip *clips[3];
  for (int i = 0; i < 3; i++)
    {
      clips[i] = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
      clips[i].sourceIn = 1.0;
      clips[i].sourceOut = 5.0;
    }
  VETimeline *timeline = project.timeline;
  [timeline appendClipsToMain: @[ clips[0], clips[1], clips[2] ]];

  NSWindow *window =
    [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1400, 300)
                                styleMask: NSBorderlessWindowMask
                                  backing: NSBackingStoreBuffered
                                    defer: NO];
  VETimelineView *view =
    [[VETimelineView alloc] initWithFrame: NSMakeRect(0, 0, 1400, 300)];
  [window setContentView: view];
  view.project = project;
  view.snappingEnabled = NO;
  DragDelegate *delegate = [DragDelegate new];
  delegate->timeline = timeline;
  view.delegate = delegate;
  CGFloat y = [view.layout yForTrack: timeline.mainTrack] + 30.0;

  /* The handle belongs to the clip under the pointer. */
  Drag(view, 11.97, 13.0, y);
  PASS(NEAR(delegate->trimTime, 13.03) || NEAR(delegate->trimTime, 13.0),
       "an end is pulled out (%.2f)", delegate->trimTime);
  Drag(view, 11.97, 18.0, y);
  PASS(NEAR(delegate->trimTime, 15.0),
       "as far as there is media (%.2f)", delegate->trimTime);
  Drag(view, 8.03, 4.0, y);
  PASS(NEAR(delegate->trimTime, 7.0),
       "and so is a beginning (%.2f)", delegate->trimTime);
  Drag(view, 8.03, 14.0, y);
  PASS(delegate->trimTime < 12.0 && delegate->trimTime > 11.8,
       "which never passes the end (%.2f)", delegate->trimTime);
  clips[2].reversed = YES;
  Drag(view, 11.97, 18.0, y);
  PASS(NEAR(delegate->trimTime, 13.0),
       "played backwards, the media ends at its beginning (%.2f)",
       delegate->trimTime);
  clips[2].reversed = NO;

  Drag(view, 2.0, 2.6, y);
  PASS(timeline.mainTrack.clips[0] == clips[0],
       "a clip moved a little stays in its place");
  Drag(view, 2.0, 4.6, y);
  PASS(timeline.mainTrack.clips[1] == clips[0]
       && timeline.mainTrack.clips[0] == clips[1],
       "moved past half of the next one it changes places with it");
  Drag(view, 6.0, 12.0, y);
  PASS(timeline.mainTrack.clips[2] == clips[0], "and goes to the end");
  Drag(view, 10.0, 1.0, y);
  PASS(timeline.mainTrack.clips[0] == clips[0], "and to the beginning");

  /* Selected clips go together. */
  VEClip *titles[2];
  for (int i = 0; i < 2; i++)
    {
      titles[i] = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
      titles[i].sourceOut = 1.0;
      titles[i].timelineStart = 1.0 + 3.0 * i;
      [[timeline trackForKind: VETrackKindTitles] addClip: titles[i]];
    }
  CGFloat above = [view.layout yForTrack:
    [timeline trackForKind: VETrackKindTitles]] + 15.0;
  view.selectedClipIDs = @[ titles[0].uniqueID, titles[1].uniqueID ];
  Drag(view, 4.5, 5.5, above);
  PASS(NEAR(titles[0].timelineStart, 2.0) && NEAR(titles[1].timelineStart, 5.0),
       "two titles move by the same time (%.2f, %.2f)",
       titles[0].timelineStart, titles[1].timelineStart);
  Drag(view, 5.5, 0.6, above);
  PASS(titles[0].timelineStart == 0.0 && NEAR(titles[1].timelineStart, 3.0),
       "and stop together at the beginning of the film (%.2f, %.2f)",
       titles[0].timelineStart, titles[1].timelineStart);
  for (int i = 0; i < 2; i++)
    [timeline dropClipWithID: titles[i].uniqueID];

  view.selectedClipIDs = @[ clips[0].uniqueID, clips[1].uniqueID ];
  NSArray *shown = timeline.mainTrack.clips;
  PASS(shown[0] == clips[0] && shown[1] == clips[1], "two clips in front");
  Drag(view, 6.0, 11.0, y);
  shown = timeline.mainTrack.clips;
  PASS(shown[0] == clips[2] && shown[1] == clips[0] && shown[2] == clips[1],
       "are moved behind the third in their order");
  Drag(view, 10.0, 1.0, y);
  view.selectedClipIDs = @[];

  /* Where the marker is drawn. */
  PASS([timeline timeOfStorylineIndex: 0 withoutClips: @[ clips[0] ]] == 0.0,
       "the marker stands at the clip while it would stay");
  PASS([timeline timeOfStorylineIndex: 1 withoutClips: @[ clips[0] ]] == 8.0,
       "after the second clip when it goes there");
  PASS([timeline timeOfStorylineIndex: 2 withoutClips: @[ clips[0] ]] == 12.0,
       "and at the end of the film");
  PASS([timeline timeOfStorylineIndex: 1 withoutClips: nil] == 4.0,
       "something new goes to the cut itself");

  view.delegate = nil;
  [delegate release];
  [arp release];
  return 0;
}
