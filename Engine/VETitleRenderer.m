/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETitleRenderer.h"
#import "VEHexColor.h"
#import "VEClip.h"


@implementation VETitleRenderer

+ (NSImage *)imageForTitlePayload:(NSDictionary *)payload
                        frameSize:(NSSize)frameSize
{
  return [self imageForTitlePayload: payload frameSize: frameSize
                         pixelScale: 1.0];
}

/* Drawing goes through an NSImage lockFocus canvas because the cairo
 * backend never syncs bitmap-rep-backed contexts outside a window
 * (flushGraphics even crashes against X11); lockFocus is the one
 * offscreen path that reliably produces pixels headless. */
+ (NSImage *)imageForTitlePayload:(NSDictionary *)payload
                        frameSize:(NSSize)frameSize
                       pixelScale:(double)pixelScale
{
  CGFloat w = frameSize.width;
  CGFloat h = frameSize.height;
  NSImage *canvas = [[NSImage alloc] initWithSize: frameSize];
  [canvas lockFocus];

  NSColor *bg = VEColorFromHexString(payload[VETitleBackgroundColorHexKey]);
  if (bg)
    {
      NSNumber *alpha = payload[VETitleBackgroundAlphaKey];
      if ([alpha isKindOfClass: [NSNumber class]])
        bg = [bg colorWithAlphaComponent: [alpha doubleValue]];
      [bg setFill];
      NSRectFillUsingOperation(NSMakeRect(0, 0, w, h), NSCompositeCopy);
    }

  NSString *text = payload[VETitleTextKey];
  if (![text isKindOfClass: [NSString class]])
    text = @"";
  CGFloat fontSize = [payload[VETitleFontSizeKey] doubleValue] * pixelScale;
  if (fontSize <= 0.0)
    fontSize = h / 8.0;
  NSString *fontName = payload[VETitleFontNameKey];
  NSFont *font = nil;
  if ([fontName isKindOfClass: [NSString class]] && fontName.length > 0)
    font = [NSFont fontWithName: fontName size: fontSize];
  if (!font)
    font = [NSFont boldSystemFontOfSize: fontSize];
  NSColor *fg = VEColorFromHexString(payload[VETitleColorHexKey]);
  if (!fg)
    fg = [NSColor whiteColor];

  NSAttributedString *attributed =
    [[NSAttributedString alloc]
        initWithString: text
            attributes: @{ NSFontAttributeName: font,
                           NSForegroundColorAttributeName: fg }];
  NSSize tsz = attributed.size;
  CGFloat margin = w / 20.0;
  NSPoint origin = NSZeroPoint;
  NSString *alignment = payload[VETitleAlignmentKey];
  if ([alignment isEqualToString: @"left"])
    origin.x = margin;
  else if ([alignment isEqualToString: @"right"])
    origin.x = w - tsz.width - margin;
  else
    origin.x = (w - tsz.width) / 2.0;
  origin.y = (h - tsz.height) / 2.0;

  /* A title that was given a place of its own is centred on it; the
   * fractions are measured from the left and from the top, while the
   * canvas counts from the bottom. */
  NSNumber *placeX = payload[VETitlePositionXKey];
  NSNumber *placeY = payload[VETitlePositionYKey];
  if ([placeX isKindOfClass: [NSNumber class]])
    origin.x = w * [placeX doubleValue] - tsz.width / 2.0;
  if ([placeY isKindOfClass: [NSNumber class]])
    origin.y = h * (1.0 - [placeY doubleValue]) - tsz.height / 2.0;
  /* Never off the canvas, whatever was asked for. */
  origin.x = MAX(0.0, MIN(origin.x, w - tsz.width));
  origin.y = MAX(0.0, MIN(origin.y, h - tsz.height));

  [attributed drawAtPoint: origin];
  [attributed release];

  [canvas unlockFocus];
  return [canvas autorelease];
}

@end
