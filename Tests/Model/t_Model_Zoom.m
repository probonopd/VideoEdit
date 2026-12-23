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
#import "VEClip+Zoom.h"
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

  [arp release];
  return 0;
}
