/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController+Range.h"

#import "VECommandStack.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VERemoveRangeCommand.h"
#import "VETimeline.h"
#import "VETimeRange.h"
#import "VETimelineView.h"
#import "VideoDocument.h"
#import "ViewerController.h"

@implementation TimelineController (Range)

- (double)frameAtPlayhead
{
  double fps = self.document.project.settings.fps;
  return round([self playheadTime] * fps) / fps;
}

- (void)markIn:(id)sender
{
  ViewerController *viewer = self.document.viewerController;
  if ([viewer showsAsset])
    {
      [viewer setInPointAction: sender];
      return;
    }
  VETimelineView *view = [self timelineView];
  double now = [self frameAtPlayhead];
  view.inPoint = fabs(view.inPoint - now) < 1e-6 ? NAN : now;
  /* A new beginning behind the old end starts another range. */
  if (view.outPoint <= view.inPoint)
    view.outPoint = NAN;
}

- (void)markOut:(id)sender
{
  ViewerController *viewer = self.document.viewerController;
  if ([viewer showsAsset])
    {
      [viewer setOutPointAction: sender];
      return;
    }
  VETimelineView *view = [self timelineView];
  double now = [self frameAtPlayhead];
  view.outPoint = fabs(view.outPoint - now) < 1e-6 ? NAN : now;
  if (view.inPoint >= view.outPoint)
    view.inPoint = NAN;
}

- (void)clearInAndOut:(id)sender
{
  (void)sender;
  ViewerController *viewer = self.document.viewerController;
  if ([viewer showsAsset])
    {
      [viewer clearInAndOut];
      return;
    }
  [self timelineView].inPoint = NAN;
  [self timelineView].outPoint = NAN;
}

/* nil without a range. */
- (VERemoveRangeCommand *)commandClosingGap:(BOOL)closesGap
{
  VETimeRange *range = [[self timelineView] markedRange];
  if (range == nil)
    return nil;
  return [[[VERemoveRangeCommand alloc]
    initWithProject: self.document.project from: range.startTime
                 to: [range endTime] closesGap: closesGap] autorelease];
}

- (void)removeRangeClosingGap:(BOOL)closesGap
{
  VERemoveRangeCommand *command = [self commandClosingGap: closesGap];
  double start = [[self timelineView] markedRange].startTime;
  if (command == nil
      || ![self.document.commandStack executeCommand: command])
    return;
  VETimelineView *view = [self timelineView];
  view.inPoint = view.outPoint = NAN;
  [self refreshAfterModelChange: self];
  [self movePlayheadTo: start];
}

- (void)rippleDeleteRange:(id)sender
{
  (void)sender;
  [self removeRangeClosingGap: YES];
}

- (void)liftRange:(id)sender
{
  (void)sender;
  [self removeRangeClosingGap: NO];
}

- (NSString *)reasonAgainstRangeAction:(SEL)action
{
  ViewerController *viewer = self.document.viewerController;
  VETimelineView *view = [self timelineView];
  if (sel_isEqual(action, @selector(markIn:))
      || sel_isEqual(action, @selector(markOut:)))
    return [viewer showsAsset]
           || [self.document.project.timeline totalDuration] > 0.0 ? nil
      : _(@"There are no clips in the timeline yet.");
  if (sel_isEqual(action, @selector(clearInAndOut:)))
    {
      BOOL set = [viewer showsAsset] ? [viewer hasInOrOutPoint]
        : !isnan(view.inPoint) || !isnan(view.outPoint);
      return set ? nil : _(@"There is no In or Out point.");
    }
  VERemoveRangeCommand *command = [self commandClosingGap: YES];
  if (command == nil)
    return _(@"Set an In point and an Out point in the timeline first.");
  return [command isValid] ? nil
    : _(@"There is nothing between the In point and the Out point.");
}

@end
