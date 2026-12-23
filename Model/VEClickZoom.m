/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClickZoom.h"
#import "VEClip+Frame.h"
#import "VEClip+Keystrokes.h"
#import "VEClip+Zoom.h"
#import "VEInputEvents.h"
#import "VEKeyframes.h"

#include <math.h>

/* The picture is there a moment before the click and stays a while. */
static const double kBefore = 0.9;
static const double kAfter = 1.5;
static const double kWay = 0.5;
/* Clicks further apart in time have nothing to do with each other. */
static const double kLongestBreak = 4.0;
/* Of the enlarged picture, the part in which clicks may lie. */
static const double kInner = 0.7;

@implementation VEClickZoom

+ (NSArray<VEClickZoom *> *)zoomsForClip:(VEClip *)clip
                                  events:(VEInputEvents *)events
                                  factor:(double)factor
                               frameSize:(NSSize)frameSize
{
  NSMutableArray<VEClickZoom *> *zooms = [NSMutableArray array];
  NSSize picture = events.pictureSize;
  if (picture.width <= 0.0 || picture.height <= 0.0)
    return zooms;
  double side = 1.0 / factor;
  double last = -INFINITY;
  NSRect places = NSZeroRect;
  VEClickZoom *zoom = nil;
  for (VEInputEvent *click in [events clicks])
    {
      double time = [clip timelineTimeAtSourceTime: click.time];
      if (isnan(time) || [clip hasZoomAtTime: time])
        continue;
      NSRect place = [VEClip areaOfFrameOfSize: frameSize
        showingPicture: NSMakeRect(click.x / picture.width,
                                   click.y / picture.height, 1e-6, 1e-6)
                ofSize: picture covering: [clip coversFrame]];
      NSRect both = NSUnionRect(places, place);
      if (zoom != nil && time - last <= kLongestBreak
          && MAX(NSWidth(both), NSHeight(both)) <= side * kInner)
        {
          places = both;
          zoom.clicks++;
        }
      else
        {
          double begin = MAX(clip.timelineStart, time - kBefore);
          /* The one before is back by then, or there is only that one. */
          double back = zoom.time + zoom.seconds + 2.0 * kWay;
          if (zoom != nil && back > begin)
            {
              zoom.seconds -= back - begin;
              if (zoom.seconds < kWay)
                {
                  zoom.seconds += back - begin;
                  continue;
                }
            }
          places = place;
          zoom = [[VEClickZoom new] autorelease];
          zoom.time = begin;
          zoom.clicks = 1;
          [zooms addObject: zoom];
        }
      last = time;
      zoom.seconds = time + kAfter - zoom.time - kWay;
      zoom.area = NSMakeRect(
        MAX(0.0, MIN(1.0 - side, NSMidX(places) - side / 2.0)),
        MAX(0.0, MIN(1.0 - side, NSMidY(places) - side / 2.0)), side, side);
    }
  for (NSUInteger i = [zooms count]; i-- > 0;)
    if (![clip canZoomAtTime: zooms[i].time])
      [zooms removeObjectAtIndex: i];
  return zooms;
}

@end
