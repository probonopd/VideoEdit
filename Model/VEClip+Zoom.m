/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip+Zoom.h"
#import "VEKeyframes.h"

#include <math.h>

static const double kWaySeconds = 0.5;
static const double kStaySeconds = 3.0;
/* Shorter than this nothing can be seen of what was zoomed to. */
static const double kShortestStay = 0.5;
/* Beyond this there are only squares. */
static const double kLargestZoom = 10.0;

@implementation VEClip (Zoom)

- (BOOL)canZoomAtTime:(double)time
{
  return self.assetID != nil && time >= self.timelineStart - 1e-6
    && time + kWaySeconds + kShortestStay <= self.timelineEnd + 1e-6;
}

static double ValueAt(VEKeyframes *track, double time, double standard)
{
  return [track isEmpty] ? standard : [track valueAtTime: time];
}

- (double)zoomToArea:(NSRect)area
              atTime:(double)time
           frameSize:(NSSize)frameSize
{
  if (![self canZoomAtTime: time]
      || NSWidth(area) <= 0.0 || NSHeight(area) <= 0.0)
    return NAN;
  double length = self.timelineDuration;
  double begin = MAX(0.0, time - self.timelineStart);
  double there = begin + kWaySeconds;
  double leave = MIN(there + kStaySeconds, length - kWaySeconds);
  BOOL returns = leave - there >= kShortestStay;
  double back = returns ? leave + kWaySeconds : length;

  double factor = MIN(kLargestZoom,
                      1.0 / MAX(NSWidth(area), NSHeight(area)));
  double sizes[2] = { frameSize.width, frameSize.height };
  double middles[2] = { NSMidX(area), NSMidY(area) };
  VEKeyframes *places[2] = { self.positionXKeyframes,
                             self.positionYKeyframes };
  double scaleBefore = ValueAt(self.scaleKeyframes, begin, 1.0);
  double scaleAfter = ValueAt(self.scaleKeyframes, back, 1.0);
  double scale = scaleBefore * factor;

  for (int i = 0; i < 2; i++)
    {
      double before = ValueAt(places[i], begin, 0.0);
      double after = ValueAt(places[i], back, 0.0);
      double value = (before - (middles[i] - 0.5) * sizes[i]) * factor;
      /* The edge of the picture stays outside the frame. */
      double most = MAX(0.0, (scale - 1.0) / 2.0) * sizes[i];
      value = MAX(-most, MIN(most, value));
      [self zoomTrack: places[i] from: before to: value back: after
                times: (double[]){ begin, there, leave, back }
              returns: returns];
    }
  [self zoomTrack: self.scaleKeyframes from: scaleBefore to: scale
             back: scaleAfter times: (double[]){ begin, there, leave, back }
          returns: returns];
  return self.timelineStart + there;
}

- (NSRect)areaOfPictureOfSize:(NSSize)pictureSize
                    seenInArea:(NSRect)area
                        atTime:(double)time
                     frameSize:(NSSize)frameSize
{
  time -= self.timelineStart;
  double fit = MIN(frameSize.width / pictureSize.width,
                   frameSize.height / pictureSize.height)
               * ValueAt(self.scaleKeyframes, time, 1.0);
  double width = pictureSize.width * fit, height = pictureSize.height * fit;
  double left = (frameSize.width - width) / 2.0
                + ValueAt(self.positionXKeyframes, time, 0.0);
  double top = (frameSize.height - height) / 2.0
               + ValueAt(self.positionYKeyframes, time, 0.0);
  return NSIntersectionRect(NSMakeRect(0.0, 0.0, 1.0, 1.0), NSMakeRect(
    (NSMinX(area) * frameSize.width - left) / width,
    (NSMinY(area) * frameSize.height - top) / height,
    NSWidth(area) * frameSize.width / width,
    NSHeight(area) * frameSize.height / height));
}

- (void)zoomTrack:(VEKeyframes *)track from:(double)before to:(double)value
             back:(double)after times:(const double[4])times
          returns:(BOOL)returns
{
  for (NSNumber *key in [track keyTimes])
    if ([key doubleValue] >= times[0] - 1e-6
        && [key doubleValue] <= times[3] + 1e-6)
      [track removeValueAtTime: [key doubleValue]];
  [track setValue: before atTime: times[0]];
  [track setStyle: VEKeyframeStyleSmooth atTime: times[0]];
  [track setValue: value atTime: times[1]];
  if (!returns)
    return;
  [track setValue: value atTime: times[2]];
  [track setStyle: VEKeyframeStyleSmooth atTime: times[2]];
  [track setValue: after atTime: times[3]];
}

@end
