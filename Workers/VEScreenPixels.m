/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEScreenPixels.h"

#include <stdint.h>
#include <stdlib.h>

/* Two columns that differ by less look the same: a menu bar may have a
 * pattern that is hardly seen. */
static const int kSameColor = 6;

@implementation VEScreenPixels
{
  NSData *_pixels;
}

@synthesize width = _width;
@synthesize height = _height;

- (instancetype)initWithPixels:(NSData *)pixels
                         width:(int)width height:(int)height
{
  self = [super init];
  if (self != nil)
    {
      if ([pixels length] != (NSUInteger)width * height * 4)
        [NSException raise: NSInvalidArgumentException
                    format: @"%lu bytes are not %d x %d pixels",
                            (unsigned long)[pixels length], width, height];
      _pixels = [pixels copy];
      _width = width;
      _height = height;
    }
  return self;
}

- (void)dealloc
{
  [_pixels release];
  [super dealloc];
}

static BOOL LookTheSame(uint32_t a, uint32_t b)
{
  for (int shift = 0; shift < 24; shift += 8)
    if (abs((int)(a >> shift & 255) - (int)(b >> shift & 255)) > kSameColor)
      return NO;
  return YES;
}

- (NSInteger)freePlaceOfWidth:(int)width distance:(int)distance
{
  const uint32_t *pixels = [_pixels bytes];
  int right = _width;
  for (int x = _width - 1; x >= 0; x--)
    {
      BOOL same = x == _width - 1;
      if (!same)
        {
          same = YES;
          for (int y = 0; y < _height && same; y++)
            same = LookTheSame(pixels[y * _width + x],
                               pixels[y * _width + x + 1]);
        }
      /* What differs is on one of the two sides of the border. */
      if (!same)
        right = x + 1;
      if (right - x >= width + 2 * distance)
        return right - distance - width;
    }
  return NSNotFound;
}

- (void)getRed:(int *)red green:(int *)green blue:(int *)blue
         ofRow:(int)row
{
  uint32_t pixel = ((const uint32_t *)[_pixels bytes])[row * _width];
  *red = pixel >> 16 & 255;
  *green = pixel >> 8 & 255;
  *blue = pixel & 255;
}

- (NSData *)portablePixmap
{
  NSMutableData *file = [NSMutableData dataWithData:
    [[NSString stringWithFormat: @"P6\n%d %d\n255\n", _width, _height]
      dataUsingEncoding: NSASCIIStringEncoding]];
  const uint32_t *pixels = [_pixels bytes];
  for (int i = 0; i < _width * _height; i++)
    {
      unsigned char color[3] = { pixels[i] >> 16 & 255, pixels[i] >> 8 & 255,
                                 pixels[i] & 255 };
      [file appendBytes: color length: 3];
    }
  return file;
}

@end
