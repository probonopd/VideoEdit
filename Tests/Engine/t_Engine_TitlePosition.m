/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A title can be put where it belongs in the frame (SPEC 15): the place
 * travels in the title's payload and the renderer draws there, so the
 * preview and the film agree. Measured on the drawn picture. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETitleRenderer.h"
#import "VEClip.h"

/* Where the bright pixels are, read straight from the bitmap: going
 * through NSColor for every pixel is far too slow for a whole frame. */
static void brightExtent(NSImage *image, double *top, double *bottom,
                         double *left, double *right)
{
  /* The renderer draws into a cached representation, so the picture is
   * taken through TIFF to get at its pixels. */
  NSBitmapImageRep *rep =
    [NSBitmapImageRep imageRepWithData: [image TIFFRepresentation]];
  unsigned char *bytes = [rep bitmapData];
  NSInteger width = [rep pixelsWide];
  NSInteger height = [rep pixelsHigh];
  NSInteger rowBytes = [rep bytesPerRow];
  NSInteger samples = [rep samplesPerPixel];
  *top = *bottom = *left = *right = -1.0;

  for (NSInteger y = 0; y < height; y++)
    {
      unsigned char *row = bytes + y * rowBytes;
      for (NSInteger x = 0; x < width; x++)
        {
          unsigned char *pixel = row + x * samples;
          BOOL opaque = samples < 4 || pixel[3] > 128;
          if (!opaque || pixel[0] < 160 || pixel[1] < 160 || pixel[2] < 160)
            continue;
          double fy = (double)y / (double)height;
          double fx = (double)x / (double)width;
          if (*top < 0.0)
            *top = fy;
          *bottom = fy;
          if (*left < 0.0 || fx < *left)
            *left = fx;
          if (fx > *right)
            *right = fx;
        }
    }
}

static NSDictionary *payloadAt(NSNumber *x, NSNumber *y)
{
  NSMutableDictionary *payload = [NSMutableDictionary dictionaryWithDictionary:
    @{ VETitleTextKey: @"HELLO",
       VETitleFontSizeKey: @48,
       VETitleColorHexKey: @"FFFFFF",
       VETitleAlignmentKey: @"center" }];
  if (x != nil)
    payload[VETitlePositionXKey] = x;
  if (y != nil)
    payload[VETitlePositionYKey] = y;
  return payload;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  NSSize frame = NSMakeSize(320, 180);
  double top, bottom, left, right;

  /* Without a place of its own a title stays in the middle, as before. */
  NSImage *centered = [VETitleRenderer imageForTitlePayload: payloadAt(nil, nil)
                                                  frameSize: frame];
  brightExtent(centered, &top, &bottom, &left, &right);
  PASS(top > 0.25 && bottom < 0.75,
       "a title without a place of its own stays in the middle "
       "(%.2f to %.2f)", top, bottom);

  NSImage *high = [VETitleRenderer imageForTitlePayload: payloadAt(@0.5, @0.12)
                                              frameSize: frame];
  brightExtent(high, &top, &bottom, &left, &right);
  PASS(top >= 0.0 && bottom < 0.4,
       "a title placed near the top is drawn there (%.2f to %.2f)",
       top, bottom);

  NSImage *low = [VETitleRenderer imageForTitlePayload: payloadAt(@0.5, @0.88)
                                             frameSize: frame];
  brightExtent(low, &top, &bottom, &left, &right);
  PASS(top > 0.6,
       "and one placed near the bottom down there (%.2f to %.2f)",
       top, bottom);

  NSImage *toTheLeft = [VETitleRenderer imageForTitlePayload: payloadAt(@0.2, @0.5)
                                                   frameSize: frame];
  brightExtent(toTheLeft, &top, &bottom, &left, &right);
  PASS(left >= 0.0 && (left + right) / 2.0 < 0.4,
       "a title placed to the left is drawn there (%.2f to %.2f)",
       left, right);

  [arp release];
  return 0;
}
