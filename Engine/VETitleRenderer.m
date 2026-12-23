/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETitleRenderer.h"
#import "VEHexColor.h"
#import "VEClip.h"


@implementation VETitleRenderer

+ (NSAttributedString *)textOfPayload:(NSDictionary *)payload
                          frameHeight:(double)frameHeight
                           pixelScale:(double)pixelScale
{
  NSString *text = payload[VETitleTextKey];
  if (![text isKindOfClass: [NSString class]])
    text = @"";
  CGFloat fontSize = [payload[VETitleFontSizeKey] doubleValue] * pixelScale;
  if (fontSize <= 0.0)
    fontSize = frameHeight / 8.0;
  NSString *fontName = payload[VETitleFontNameKey];
  NSFont *font = nil;
  if ([fontName isKindOfClass: [NSString class]] && fontName.length > 0)
    font = [NSFont fontWithName: fontName size: fontSize];
  if (!font)
    font = [NSFont boldSystemFontOfSize: fontSize];
  NSColor *fg = VEColorFromHexString(payload[VETitleColorHexKey]);
  if (!fg)
    fg = [NSColor whiteColor];

  NSMutableParagraphStyle *style =
    [[[NSParagraphStyle defaultParagraphStyle] mutableCopy] autorelease];
  NSString *alignment = payload[VETitleAlignmentKey];
  [style setAlignment: [alignment isEqualToString: @"left"]
    ? NSLeftTextAlignment : [alignment isEqualToString: @"right"]
      ? NSRightTextAlignment : NSCenterTextAlignment];
  return [[[NSAttributedString alloc]
    initWithString: text
        attributes: @{ NSFontAttributeName: font,
                       NSForegroundColorAttributeName: fg,
                       NSParagraphStyleAttributeName: style }] autorelease];
}

/* The size of the plate goes by the text, not by its number of lines. */
+ (double)lineHeightOfPayload:(NSDictionary *)payload
                  frameHeight:(double)frameHeight
                   pixelScale:(double)pixelScale
{
  NSMutableDictionary *line =
    [NSMutableDictionary dictionaryWithDictionary: payload];
  line[VETitleTextKey] = @"X";
  return [[self textOfPayload: line frameHeight: frameHeight
                   pixelScale: pixelScale] size].height;
}

+ (int)heightOfTextInTitlePayload:(NSDictionary *)payload
                        frameSize:(NSSize)frameSize
                       pixelScale:(double)pixelScale
{
  return MAX(2, (int)ceil([[self textOfPayload: payload
                                   frameHeight: frameSize.height
                                    pixelScale: pixelScale] size].height));
}

+ (NSImage *)imageForTitlePayload:(NSDictionary *)payload
                        frameSize:(NSSize)frameSize
{
  return [self imageForTitlePayload: payload frameSize: frameSize
                         pixelScale: 1.0];
}

/* What the plate has more than the text on each side. */
+ (NSSize)edgeOfPlateWithLineHeight:(double)lineHeight
{
  return NSMakeSize(lineHeight * 0.45, lineHeight * 0.15);
}

/* The rectangle of the text alone, as the canvas counts. */
+ (NSRect)placeOfText:(NSAttributedString *)attributed
              payload:(NSDictionary *)payload
            frameSize:(NSSize)frameSize
           pixelScale:(double)pixelScale
{
  CGFloat w = frameSize.width, h = frameSize.height;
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
  /* Never off the canvas, whatever was asked for. A text that is too high
   * begins at the top. */
  double lineHeight = [self lineHeightOfPayload: payload frameHeight: h
                                     pixelScale: pixelScale];
  NSSize edge = [payload[VETitlePlateKey] boolValue]
    ? [self edgeOfPlateWithLineHeight: lineHeight] : NSZeroSize;
  origin.x = MAX(edge.width, MIN(origin.x, w - tsz.width - edge.width));
  origin.y = MIN(MAX(edge.height, origin.y), h - tsz.height - edge.height);
  return NSMakeRect(origin.x, origin.y, tsz.width, tsz.height);
}

+ (NSRect)placeOfTitlePayload:(NSDictionary *)payload
                    frameSize:(NSSize)frameSize
{
  NSRect place = [self placeOfText: [self textOfPayload: payload
                                            frameHeight: frameSize.height
                                             pixelScale: 1.0]
                           payload: payload frameSize: frameSize
                        pixelScale: 1.0];
  if ([payload[VETitlePlateKey] boolValue] && NSWidth(place) > 0.0
      && VEColorFromHexString(payload[VETitleBackgroundColorHexKey]) != nil)
    {
      NSSize edge = [self edgeOfPlateWithLineHeight:
        [self lineHeightOfPayload: payload frameHeight: frameSize.height
                       pixelScale: 1.0]];
      place = NSInsetRect(place, -edge.width, -edge.height);
    }
  place.origin.y = frameSize.height - NSMaxY(place);
  return place;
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
  BOOL hasPlate = [payload[VETitlePlateKey] boolValue];
  if (bg)
    {
      NSNumber *alpha = payload[VETitleBackgroundAlphaKey];
      if ([alpha isKindOfClass: [NSNumber class]])
        bg = [bg colorWithAlphaComponent: [alpha doubleValue]];
      [bg setFill];
      if (!hasPlate)
        NSRectFillUsingOperation(NSMakeRect(0, 0, w, h), NSCompositeCopy);
    }

  NSAttributedString *attributed = [self textOfPayload: payload
                                           frameHeight: h
                                            pixelScale: pixelScale];
  NSRect place = [self placeOfText: attributed payload: payload
                         frameSize: frameSize pixelScale: pixelScale];
  NSSize tsz = place.size;
  NSPoint origin = place.origin;

  if (bg && hasPlate && tsz.width > 0.0)
    {
      double lineHeight = [self lineHeightOfPayload: payload frameHeight: h
                                         pixelScale: pixelScale];
      NSSize edge = [self edgeOfPlateWithLineHeight: lineHeight];
      NSRect plate = NSInsetRect(place, -edge.width, -edge.height);
      double radius = lineHeight * 0.3;
      [[NSBezierPath bezierPathWithRoundedRect: plate xRadius: radius
                                       yRadius: radius] fill];
    }

  /* Several lines are aligned with each other in their own rectangle. */
  if ([[attributed string] rangeOfString: @"\n"].location == NSNotFound)
    [attributed drawAtPoint: origin];
  else
    [attributed drawInRect: NSMakeRect(origin.x, origin.y,
                                       ceil(tsz.width) + 1.0, tsz.height)];

  [canvas unlockFocus];
  return [canvas autorelease];
}

@end
