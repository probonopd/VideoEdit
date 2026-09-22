/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEHexColor.h"

NSColor *VEColorFromHexString(NSString *hex)
{
  if (![hex isKindOfClass: [NSString class]] || [hex length] == 0)
    return nil;
  NSString *digits = [hex stringByReplacingOccurrencesOfString: @"#"
                                                    withString: @""];
  if ([digits length] != 6 && [digits length] != 8)
    return nil;
  unsigned long value = strtoul([digits UTF8String], NULL, 16);
  double r, g, b, a = 1.0;
  if ([digits length] == 6)
    {
      r = ((value >> 16) & 0xFF) / 255.0;
      g = ((value >> 8) & 0xFF) / 255.0;
      b = (value & 0xFF) / 255.0;
    }
  else
    {
      r = ((value >> 24) & 0xFF) / 255.0;
      g = ((value >> 16) & 0xFF) / 255.0;
      b = ((value >> 8) & 0xFF) / 255.0;
      a = (value & 0xFF) / 255.0;
    }
  return [NSColor colorWithCalibratedRed: r green: g blue: b alpha: a];
}

NSString *VEHexStringFromColor(NSColor *color)
{
  NSColor *rgb = [color colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  if (rgb == nil)
    return @"#000000";
  CGFloat r, g, b, a;
  [rgb getRed: &r green: &g blue: &b alpha: &a];
  return [NSString stringWithFormat: @"#%02X%02X%02X",
          (int)lround(r * 255.0), (int)lround(g * 255.0),
          (int)lround(b * 255.0)];
}
