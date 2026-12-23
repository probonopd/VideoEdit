/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip+Keystrokes.h"
#import "VEInputEvents.h"
#import "VETitleTemplate.h"

#include <math.h>

/* Less than this cannot be read. */
static const double kShortestCaption = 0.2;

@implementation VEClip (Keystrokes)

- (BOOL)isKeystrokeCaption
{
  return [self.titlePayload[VETitleRoleKey]
           isEqual: VETitleRoleKeystroke];
}

/* Searched rather than calculated, so that it is always the inverse of
 * what the picture does, with any speed and in both directions. */
- (double)timelineTimeAtSourceTime:(double)time
{
  if (self.isFrozen)
    return NAN;
  double low = self.timelineStart, high = self.timelineEnd;
  double first = [self sourceTimeAtTimelineTime: low];
  double last = [self sourceTimeAtTimelineTime: high];
  if (time < MIN(first, last) - 1e-6 || time > MAX(first, last) + 1e-6)
    return NAN;
  for (int i = 0; i < 50; i++)
    {
      double middle = (low + high) / 2.0;
      double shown = [self sourceTimeAtTimelineTime: middle];
      if ((shown < time) == (first < last))
        low = middle;
      else
        high = middle;
    }
  return (low + high) / 2.0;
}

+ (VEClip *)captionWithText:(NSString *)text seconds:(double)seconds
                frameHeight:(double)height
{
  VETitleTemplate *style = [VETitleTemplate templateWithID: @"keystroke"];
  if (style == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"Title style keystroke is missing"];
  VEClip *clip = [[VEClip titleClipWithText: text durationSeconds: seconds
                              usingTemplate: style] autorelease];
  NSMutableDictionary *payload =
    [NSMutableDictionary dictionaryWithDictionary: clip.titlePayload];
  /* Style sizes are pixels of a frame of 1080 lines. */
  payload[VETitleFontSizeKey] = @(round(style.fontSize * height / 1080.0));
  payload[VETitlePlateKey] = @(style.hasPlate);
  payload[VETitlePositionXKey] = @0.5;
  payload[VETitlePositionYKey] = @(style.positionY);
  payload[VETitleRoleKey] = VETitleRoleKeystroke;
  clip.titlePayload = payload;
  return clip;
}

- (NSArray<VEClip *> *)keystrokeCaptionsFromEvents:(VEInputEvents *)events
                                       frameHeight:(double)height
{
  NSMutableArray<VEClip *> *captions = [NSMutableArray array];
  for (VEKeyCaption *caption in [events keyCaptions])
    {
      double start = [self timelineTimeAtSourceTime: caption.start];
      if (isnan(start))
        continue;
      VEClip *clip = [VEClip captionWithText: caption.text
                                     seconds: caption.end - caption.start
                                 frameHeight: height];
      clip.timelineStart = start;
      [captions addObject: clip];
    }
  [captions sortUsingDescriptors: @[ [[[NSSortDescriptor alloc]
    initWithKey: @"timelineStart" ascending: YES] autorelease] ]];
  /* As long as they can be read, whatever the speed of the picture is, but
   * never two at a time and none after the picture is over. */
  for (NSUInteger i = [captions count]; i-- > 0; )
    {
      double end = i + 1 < [captions count] ? captions[i + 1].timelineStart
                                            : self.timelineEnd;
      if (captions[i].timelineEnd > end)
        [captions[i] setTimelineEndTime: end];
      if (captions[i].timelineDuration < kShortestCaption)
        [captions removeObjectAtIndex: i];
    }
  return captions;
}

@end
