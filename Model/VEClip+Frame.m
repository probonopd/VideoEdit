/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip+Frame.h"
#import "VEEffect.h"
#import "VEKeyframes.h"

static void Multiply(VEKeyframes *track, double factor)
{
  for (NSNumber *time in [track keyTimes])
    {
      double at = [time doubleValue];
      [track setValue: [track valueAtTime: at] * factor atTime: at];
    }
}

@implementation VEClip (Frame)

- (BOOL)coversFrame
{
  return !self.isTitleClip
    && (self.fillsFrame || self.autoMotionPreset != VEAutoMotionPresetNone);
}

+ (double)scaleOfPictureOfSize:(NSSize)picture
                       inFrame:(NSSize)frame
                      covering:(BOOL)covers
{
  double across = frame.width / picture.width;
  double down = frame.height / picture.height;
  return covers ? MAX(across, down) : MIN(across, down);
}

+ (BOOL)pictureOfSize:(NSSize)picture hasShapeOfFrame:(NSSize)frame
{
  double shape = picture.width * frame.height / (picture.height * frame.width);
  return MAX(shape, 1.0 / shape) < 1.005;
}

- (BOOL)isEnlarged
{
  for (NSNumber *time in [self.scaleKeyframes keyTimes])
    if ([self.scaleKeyframes valueAtTime: [time doubleValue]] > 1.0)
      return YES;
  return NO;
}

- (void)adaptFromFrame:(NSSize)before
               toFrame:(NSSize)after
       ofPictureOfSize:(NSSize)picture
{
  double across = after.width / before.width;
  double down = after.height / before.height;

  if (self.isTitleClip)
    {
      NSMutableDictionary *payload =
        [NSMutableDictionary dictionaryWithDictionary: self.titlePayload];
      payload[VETitleFontSizeKey] =
        @([payload[VETitleFontSizeKey] doubleValue] * across);
      self.titlePayload = payload;
    }

  for (VEEffect *effect in self.effects)
    {
      NSDictionary *factors = @{
        @"blur": @{ @"radius": @(across) },
        @"resize": @{ @"width": @(across), @"height": @(down) }
      }[effect.effectID];
      for (NSString *name in factors)
        [effect setNumber: [effect valueForParameterNamed: name]
                           * [factors[name] doubleValue]
            forParameterNamed: name];
    }

  if (!self.isTitleClip && picture.width > 0.0 && picture.height > 0.0
      && [self isEnlarged])
    across = down =
      [VEClip scaleOfPictureOfSize: picture inFrame: after
                          covering: [self coversFrame]]
      / [VEClip scaleOfPictureOfSize: picture inFrame: before
                            covering: [self coversFrame]];
  Multiply(self.positionXKeyframes, across);
  Multiply(self.positionYKeyframes, down);
}

@end
