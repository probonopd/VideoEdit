/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip+Titles.h"

#import "VETitleTemplate.h"

#include <math.h>

@implementation VEClip (Titles)

+ (VEClip *)titleWithText:(NSString *)text
                  seconds:(double)seconds
                    style:(VETitleTemplate *)style
              frameHeight:(double)height
{
  VEClip *clip = [[VEClip titleClipWithText: text durationSeconds: seconds]
                   autorelease];
  [clip takeStyle: style frameHeight: height];
  return clip;
}

- (void)takeStyle:(VETitleTemplate *)style frameHeight:(double)height
{
  NSMutableDictionary *payload = [NSMutableDictionary dictionary];
  for (NSString *key in @[ VETitleTextKey, VETitleRoleKey ])
    if (self.titlePayload[key] != nil)
      payload[key] = self.titlePayload[key];
  payload[VETitleFontNameKey] = style.fontName;
  payload[VETitleFontSizeKey] = @(round(style.fontSize * height / 1080.0));
  payload[VETitleColorHexKey] = style.textColorHex;
  /* A title without a background color has no background at all. */
  if (style.hasBackground)
    {
      payload[VETitleBackgroundColorHexKey] = style.backgroundColorHex;
      payload[VETitleBackgroundAlphaKey] = @(style.backgroundAlpha);
    }
  if (style.hasPlate)
    payload[VETitlePlateKey] = @YES;
  payload[VETitleAlignmentKey] = style.alignment;
  payload[VETitlePositionXKey] = @(style.positionX);
  payload[VETitlePositionYKey] = @(style.positionY);
  payload[VETitleFadeInSecondsKey] = @(style.fadeIn);
  payload[VETitleFadeOutSecondsKey] = @(style.fadeOut);
  payload[VETitleAnimationDurationKey] = @(style.animationDuration);
  self.titlePayload = payload;
}

- (void)changeTitle:(NSDictionary *)changes
{
  NSMutableDictionary *payload =
    [NSMutableDictionary dictionaryWithDictionary: self.titlePayload];
  for (NSString *key in changes)
    if (changes[key] == [NSNull null])
      [payload removeObjectForKey: key];
    else
      payload[key] = changes[key];
  self.titlePayload = payload;
}

@end
