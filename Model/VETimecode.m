/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimecode.h"
#import "VENumberText.h"

@implementation VETimecode

+ (NSString *)stringFromSeconds:(double)seconds fps:(double)fps
{
  if (seconds < 0.0 || isnan(seconds))
    seconds = 0.0;
  if (fps <= 0.0)
    fps = 1.0;

  /* Counted in frames throughout, so that a time which is a hair below a
   * second boundary cannot show up as frame number fps. */
  long long frames = (long long) llround(seconds * fps);
  long long perSecond = (long long) llround(fps);
  if (perSecond < 1)
    perSecond = 1;

  long long frame = frames % perSecond;
  long long totalSeconds = frames / perSecond;
  return [NSString stringWithFormat: @"%02lld:%02lld:%02lld:%02lld",
                   totalSeconds / 3600, (totalSeconds / 60) % 60,
                   totalSeconds % 60, frame];
}

+ (double)secondsFromString:(NSString *)text fps:(double)fps
{
  NSString *trimmed = [text stringByTrimmingCharactersInSet:
                        [NSCharacterSet whitespaceCharacterSet]];
  if ([trimmed length] == 0)
    return -1.0;
  if (fps <= 0.0)
    fps = 1.0;

  NSArray<NSString *> *parts = [trimmed componentsSeparatedByString: @":"];
  NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
  if ([parts count] == 1)
    {
      NSCharacterSet *allowed =
        [NSCharacterSet characterSetWithCharactersInString: @"0123456789.,"];
      if ([trimmed rangeOfCharacterFromSet:
             [allowed invertedSet]].location != NSNotFound)
        return -1.0;
      return [VENumberText doubleFromString: trimmed];
    }
  if ([parts count] < 2 || [parts count] > 4)
    return -1.0;

  double values[4] = { 0.0, 0.0, 0.0, 0.0 };
  NSUInteger index = 0;
  for (NSString *part in parts)
    {
      if ([part length] == 0
          || [part rangeOfCharacterFromSet:
                [digits invertedSet]].location != NSNotFound)
        return -1.0;
      values[index++] = [part doubleValue];
    }

  /* The last part is always frames when four parts are given, seconds
   * otherwise. */
  if ([parts count] == 4)
    return values[0] * 3600.0 + values[1] * 60.0 + values[2]
           + values[3] / fps;
  if ([parts count] == 3)
    return values[0] * 3600.0 + values[1] * 60.0 + values[2];
  return values[0] * 60.0 + values[1];
}

@end
