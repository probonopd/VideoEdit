/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Zoom to Area: the chosen part fills the frame exactly, the clip is then
 * what it was, and near its end there is less of it. */

#import <Foundation/Foundation.h>
#include <math.h>
#import "Testing.h"
#import "VEClip.h"
#import "VEClickZoom.h"
#import "VEClip+Zoom.h"
#import "VEInputEvents.h"
#import "VEKeyframes.h"

static const double W = 1920.0, H = 1080.0;

static VEClip *Clip(void)
{
  VEClip *clip = [[VEClip clipWithAssetID: @"a"] autorelease];
  clip.sourceOut = 10.0;
  clip.timelineStart = 20.0;
  return clip;
}

/* Where a place of the picture is in the frame at a time of the clip. */
static NSPoint Seen(VEClip *clip, double x, double y, double time)
{
  double scale = [clip.scaleKeyframes valueAtTime: time];
  return NSMakePoint(
    0.5 + (x - 0.5) * scale + [clip.positionXKeyframes valueAtTime: time] / W,
    0.5 + (y - 0.5) * scale + [clip.positionYKeyframes valueAtTime: time] / H);
}

static BOOL At(NSPoint p, double x, double y)
{
  return fabs(p.x - x) < 1e-6 && fabs(p.y - y) < 1e-6;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSSize frame = NSMakeSize(W, H);

  VEClip *clip = Clip();
  double there = [clip zoomToArea: NSMakeRect(0.1, 0.5, 0.25, 0.25)
                           atTime: 22.0 frameSize: frame];
  PASS(fabs(there - 22.5) < 1e-9, "it is there after half a second");
  PASS(At(Seen(clip, 0.1, 0.5, 2.5), 0.0, 0.0)
       && At(Seen(clip, 0.35, 0.75, 2.5), 1.0, 1.0)
       && At(Seen(clip, 0.35, 0.75, 5.5), 1.0, 1.0),
       "the area fills the frame and stays");
  PASS(At(Seen(clip, 0.1, 0.5, 2.0), 0.1, 0.5)
       && At(Seen(clip, 0.1, 0.5, 6.0), 0.1, 0.5)
       && At(Seen(clip, 0.1, 0.5, 0.0), 0.1, 0.5)
       && At(Seen(clip, 0.1, 0.5, 9.0), 0.1, 0.5),
       "before and afterwards the picture is as it was");
  PASS([clip.scaleKeyframes styleAtTime: 2.0] == VEKeyframeStyleSmooth,
       "the way eases in and out");

  /* From within a zoom the area is one of what is seen. */
  double first = [clip.scaleKeyframes valueAtTime: 3.0];
  NSPoint corner = NSMakePoint(0.1 + 0.25 * 0.5, 0.5 + 0.25 * 0.5);
  [clip zoomToArea: NSMakeRect(0.5, 0.5, 0.5, 0.5) atTime: 23.0
         frameSize: frame];
  PASS(fabs([clip.scaleKeyframes valueAtTime: 3.5] - 2.0 * first) < 1e-6
       && At(Seen(clip, corner.x, corner.y, 3.5), 0.0, 0.0),
       "a zoom can go further into another one");

  /* Near the end. */
  clip = Clip();
  [clip zoomToArea: NSMakeRect(0.0, 0.0, 0.5, 0.5) atTime: 27.0
         frameSize: frame];
  PASS([clip.scaleKeyframes valueAtTime: 9.4] == 2.0
       && [clip.scaleKeyframes valueAtTime: 10.0] == 1.0,
       "near the end it stays less long");
  clip = Clip();
  [clip zoomToArea: NSMakeRect(0.0, 0.0, 0.5, 0.5) atTime: 28.8
         frameSize: frame];
  PASS([clip.scaleKeyframes valueAtTime: 10.0] == 2.0,
       "or to the end of the clip");
  PASS(![clip canZoomAtTime: 29.5] && ![clip canZoomAtTime: 19.0]
       && isnan([clip zoomToArea: NSMakeRect(0, 0, 0.5, 0.5) atTime: 29.5
                       frameSize: frame]), "but not without any time");
  PASS([clip.positionXKeyframes valueAtTime: 9.5] == W / 2.0,
       "no edge of the picture comes into the frame");

  /* What is seen there, for hiding it: a square picture in a wide frame,
   * and the same one enlarged and moved. */
  clip = Clip();
  NSRect part = [clip areaOfPictureOfSize: NSMakeSize(500, 500)
                               seenInArea: NSMakeRect(0.5, 0.5, 0.5, 0.25)
                                   atTime: 21.0 frameSize: frame];
  PASS(fabs(NSMinX(part) - 0.5) < 1e-6 && fabs(NSMinY(part) - 0.5) < 1e-6
       && fabs(NSMaxX(part) - 1.0) < 1e-6 && fabs(NSMaxY(part) - 0.75) < 1e-6,
       "an area of the frame is one of the picture");
  [clip zoomToArea: NSMakeRect(0.1, 0.5, 0.25, 0.25) atTime: 22.0
         frameSize: frame];
  part = [clip areaOfPictureOfSize: NSMakeSize(W, H)
                        seenInArea: NSMakeRect(0.0, 0.0, 1.0, 1.0)
                            atTime: 23.0 frameSize: frame];
  PASS(fabs(NSMinX(part) - 0.1) < 1e-6 && fabs(NSMinY(part) - 0.5) < 1e-6
       && fabs(NSWidth(part) - 0.25) < 1e-6, "also within a zoom");

  /* Taking a zoom out again. */
  clip = Clip();
  [clip zoomToArea: NSMakeRect(0, 0, 0.5, 0.5) atTime: 20.0
        forSeconds: 1.0 frameSize: frame];
  [clip zoomToArea: NSMakeRect(0.5, 0, 0.5, 0.5) atTime: 24.0
        forSeconds: 1.0 frameSize: frame];
  PASS([clip hasZoomAtTime: 21.0] && ![clip hasZoomAtTime: 23.0],
       "a zoom is found where it is");
  [clip removeZoomAtTime: 21.0];
  PASS([clip.scaleKeyframes valueAtTime: 1.0] == 1.0
       && [clip.scaleKeyframes valueAtTime: 5.0] == 2.0,
       "one is taken out and the other stays");
  [clip removeZoomAtTime: 25.0];
  PASS([clip.scaleKeyframes isEmpty] && [clip.positionXKeyframes isEmpty]
       && [clip.positionYKeyframes isEmpty], "nothing is left of the last");

  /* Zooms where something was clicked: two clicks close to each other, one
   * later elsewhere, and one that the zoom before leaves no time for. */
  NSMutableArray *list = [NSMutableArray array];
  double clicks[4][3] = { { 2.0, 200, 200 }, { 4.0, 300, 250 },
                          { 7.0, 1500, 900 }, { 7.3, 100, 100 } };
  for (int i = 0; i < 4; i++)
    {
      VEInputEvent *click = [[VEInputEvent new] autorelease];
      click.kind = VEInputEventClick;
      click.time = clicks[i][0];
      click.x = clicks[i][1];
      click.y = clicks[i][2];
      [list addObject: click];
    }
  VEInputEvents *events = [[[VEInputEvents alloc] initWithEvents: list
    pictureSize: NSMakeSize(1920, 1080)] autorelease];
  clip = Clip();
  NSArray<VEClickZoom *> *zooms = [VEClickZoom zoomsForClip: clip
    events: events factor: 2.0 frameSize: frame];
  PASS([zooms count] == 2 && zooms[0].clicks == 2
       && fabs(zooms[0].time - 21.1) < 1e-6
       && fabs(zooms[0].time + 0.5 + zooms[0].seconds - 25.5) < 1e-6
       && NSEqualRects(zooms[0].area, NSMakeRect(0, 0, 0.5, 0.5)),
       "clicks that belong together get one zoom (%d)", (int)[zooms count]);
  PASS(NSEqualRects(zooms[1].area, NSMakeRect(0.5, 0.5, 0.5, 0.5))
       && zooms[1].time >= zooms[0].time + zooms[0].seconds + 1.0 - 1e-6,
       "another place gets the next, after the first is back");
  for (VEClickZoom *zoom in zooms)
    [clip zoomToArea: zoom.area atTime: zoom.time forSeconds: zoom.seconds
           frameSize: frame];
  PASS([[VEClickZoom zoomsForClip: clip events: events factor: 2.0
                        frameSize: frame] count] <= 1,
       "none is suggested where there is one");

  [arp release];
  return 0;
}
