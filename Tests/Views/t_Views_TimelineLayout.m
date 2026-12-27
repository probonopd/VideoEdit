/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for the timeline row geometry: one row per track
 * in display order, so tracks added beyond the four defaults get their own
 * row, hit-testing and dividers. Headless: the layout is pure geometry. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VETimelineLayout.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"

static VETimelineLayout *layoutFor(VETimeline *timeline)
{
  VETimelineLayout *layout = [[VETimelineLayout new] autorelease];
  layout.timeline = timeline;
  return layout;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- without a timeline there are no rows --- */
  {
    VETimelineLayout *layout = [[VETimelineLayout new] autorelease];
    PASS([[layout tracksTopToBottom] count] == 0, "no timeline, no rows");
    PASS([layout contentHeight] == layout.rulerHeight,
         "no timeline, nothing but the ruler");
    PASS([layout trackAtY: layout.rulerHeight + 10.0] == nil, "no timeline, nothing to hit");
  }

  /* --- one row per track, in display order --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETimelineLayout *layout = layoutFor(tl);
    VETrack *overlay = [tl trackForKind: VETrackKindOverlay];
    VETrack *overlay2 = [tl addTrackOfKind: VETrackKindOverlay
                                 mediaType: VETrackMediaTypeVideo];
    CGFloat gap = layout.trackGap;

    PASS([[layout tracksTopToBottom] isEqual: [tl tracksInDisplayOrder]],
         "rows follow the timeline's display order");
    VETrack *titles = [tl trackForKind: VETrackKindTitles];
    CGFloat below = layout.rulerHeight + titles.effectiveHeight + gap;
    PASS([layout yForTrack: titles] == layout.rulerHeight,
         "the titles are the top row, below the ruler");
    PASS([layout trackAtY: layout.rulerHeight - 1.0] == nil,
         "the ruler hits no track");
    PASS([layout yForTrack: overlay2] == below, "then the newest overlay");
    PASS([layout yForTrack: overlay] == below + overlay2.effectiveHeight + gap,
         "the first overlay moves down by one row");

    CGFloat total = layout.rulerHeight;
    for (VETrack *t in tl.tracks)
      total += t.effectiveHeight + gap;
    PASS([layout contentHeight] == total, "the content covers every track");

    layout.showsSubtitles = YES;
    PASS([layout yForTrack: titles] == layout.pinnedHeight
         && layout.pinnedHeight > layout.rulerHeight
                                  + [layout subtitleRowHeight],
         "subtitles stand between the ruler and the tracks");
  }

  /* --- hit-testing rows and gaps --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETimelineLayout *layout = layoutFor(tl);
    VETrack *music2 = [tl addTrackOfKind: VETrackKindMusic
                               mediaType: VETrackMediaTypeAudio];
    CGFloat rowY = [layout yForTrack: music2];
    CGFloat rowBottom = rowY + [layout rowHeightForTrack: music2];

    PASS([layout trackAtY: rowY + 1.0] == music2, "a point inside a row hits that track");
    PASS([layout trackAtY: rowBottom + 1.0] == nil, "the gap below a row hits no track");
    PASS([layout trackAtY: -1.0] == nil, "above the first row hits no track");
    PASS([layout trackAtY: [layout contentHeight] + 5.0] == nil,
         "below the last row hits no track");

    NSArray *rows = [layout tracksTopToBottom];
    PASS([layout trackNearestY: -20.0] == [rows firstObject],
         "dragging above the rows targets the top row");
    PASS([layout trackNearestY: [layout contentHeight] + 50.0] == [rows lastObject],
         "dragging below the rows targets the bottom row");
    PASS([layout trackNearestY: rowBottom + 1.0] == music2,
         "a gap belongs to the row above it");

    VETrack *hit = nil;
    NSPoint p = NSMakePoint(120.0, rowY + 2.0);
    double time = [layout timeAtPoint: p outTrack: &hit];
    PASS(hit == music2
         && time == (120.0 - layout.headerWidth) / layout.pixelsPerSecond,
         "timeAtPoint reports the time and the track under the point");
  }

  /* --- dividers between rows, including below the storyline --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETimelineLayout *layout = layoutFor(tl);
    VETrack *main = tl.mainTrack;
    CGFloat expected = [layout yForTrack: main] + [layout rowHeightForTrack: main]
                       + layout.trackGap * 0.5;
    CGFloat dividerY = [layout dividerYForTrack: main];
    PASS(dividerY == expected, "the divider sits in the middle of the gap below a row");
    PASS([layout trackForDividerAtY: dividerY] == main,
         "the storyline's divider resizes the storyline");
    PASS([layout trackForDividerAtY: [layout yForTrack: main] + 5.0] == nil,
         "inside a row there is no divider");
  }

  /* --- a taller row pushes the rows below it down --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETimelineLayout *layout = layoutFor(tl);
    VETrack *overlay = [tl trackForKind: VETrackKindOverlay];
    CGFloat mainYBefore = [layout yForTrack: tl.mainTrack];
    overlay.height = overlay.effectiveHeight + 30.0;
    PASS([layout yForTrack: tl.mainTrack] == mainYBefore + 30.0,
         "rows below a taller row move down");
  }

  /* --- clip rectangles sit in their own track's row --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETimelineLayout *layout = layoutFor(tl);
    VETrack *overlay2 = [tl addTrackOfKind: VETrackKindOverlay
                                 mediaType: VETrackMediaTypeVideo];
    VEClip *clip = [[VEClip new] autorelease];
    clip.sourceIn = 0.0;
    clip.sourceOut = 2.0;
    clip.timelineStart = 1.0;
    NSRect r = [layout clipRectForClip: clip inTrack: overlay2];
    PASS(NSMinY(r) == [layout yForTrack: overlay2]
         && NSHeight(r) == [layout rowHeightForTrack: overlay2],
         "a clip is drawn in its own track's row");
    PASS(NSMinX(r) == [layout xForTime: 1.0]
         && NSWidth(r) == [layout widthForDuration: 2.0],
         "at its time position, right of the track headers");
  }

  /* --- tracks outside the timeline are a programming error --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETimelineLayout *layout = layoutFor(tl);
    VETrack *stranger = [[VETrack new] autorelease];
    PASS_EXCEPTION((void)[layout yForTrack: stranger], NSInvalidArgumentException,
                   "asking for a foreign track's row raises");
  }

  [arp release];
  return 0;
}
