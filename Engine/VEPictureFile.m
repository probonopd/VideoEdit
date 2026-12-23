/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEPictureFile.h"

#include <string.h>
#include <zlib.h>

static void VEPutLong(unsigned char *to, unsigned long value)
{
  for (int i = 0; i < 4; i++)
    to[i] = (value >> (24 - 8 * i)) & 0xff;
}

static void VEAppendChunk(NSMutableData *png, const char *type,
                          const void *bytes, size_t length)
{
  unsigned char number[4];
  VEPutLong(number, length);
  [png appendBytes: number length: 4];
  [png appendBytes: type length: 4];
  if (length > 0)
    [png appendBytes: bytes length: length];
  uLong sum = crc32(crc32(0, NULL, 0), (const Bytef *) type, 4);
  if (length > 0)
    sum = crc32(sum, bytes, length);
  VEPutLong(number, sum);
  [png appendBytes: number length: 4];
}

@implementation VEPictureFile

/* In a PNG the colours are not multiplied with the opacity, in the pictures
 * the toolkit draws they are. */
+ (NSData *)PNGOfBitmap:(NSBitmapImageRep *)rep
{
  if ([rep samplesPerPixel] != 4 || [rep bitsPerSample] != 8
      || [rep isPlanar] || [rep bitmapData] == NULL)
    return nil;
  BOOL multiplied =
    ([rep bitmapFormat] & NSAlphaNonpremultipliedBitmapFormat) == 0;
  int w = [rep pixelsWide], h = [rep pixelsHigh];
  const unsigned char *from = [rep bitmapData];
  NSInteger bytesPerRow = [rep bytesPerRow];
  /* Every line begins with the number of its filter, 0 for none. */
  size_t line = 1 + (size_t) w * 4;
  NSMutableData *pixels = [NSMutableData dataWithLength: line * h];
  unsigned char *to = [pixels mutableBytes];
  for (int y = 0; y < h; y++)
    {
      const unsigned char *p = from + y * bytesPerRow;
      unsigned char *q = to + y * line + 1;
      for (int x = 0; x < w; x++, p += 4, q += 4)
        {
          int alpha = p[3];
          if (alpha == 0)
            continue;
          if (alpha == 255 || !multiplied)
            memcpy(q, p, 4);
          else
            {
              for (int i = 0; i < 3; i++)
                q[i] = MIN(255, (p[i] * 255 + alpha / 2) / alpha);
              q[3] = alpha;
            }
        }
    }

  uLongf length = compressBound([pixels length]);
  NSMutableData *packed = [NSMutableData dataWithLength: length];
  if (compress2([packed mutableBytes], &length, to, [pixels length], 1)
      != Z_OK)
    return nil;

  NSMutableData *png = [NSMutableData dataWithCapacity: length + 64];
  [png appendBytes: "\x89PNG\r\n\x1a\n" length: 8];
  unsigned char header[13] = { 0 };
  VEPutLong(header, w);
  VEPutLong(header + 4, h);
  header[8] = 8;   // bits
  header[9] = 6;   // RGBA
  VEAppendChunk(png, "IHDR", header, sizeof(header));
  VEAppendChunk(png, "IDAT", [packed bytes], length);
  VEAppendChunk(png, "IEND", NULL, 0);
  return png;
}

@end
