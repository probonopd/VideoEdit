/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VELook.h"

#import <GNUstepGUI/GSTheme.h>

@implementation VELook

+ (BOOL)hasBuiltInTheme
{
  /* Every other theme is a subclass in a bundle of its own. */
  return [[GSTheme theme] isMemberOfClass: [GSTheme class]];
}

+ (NSBezelStyle)pushButtonBezelStyle
{
  return [self hasBuiltInTheme] ? NSRegularSquareBezelStyle
                                : NSRoundedBezelStyle;
}

+ (NSColor *)colorFromHex:(NSString *)hex
{
  unsigned int rgb = 0;
  NSScanner *scanner = [NSScanner scannerWithString:
    [hex stringByReplacingOccurrencesOfString: @"#" withString: @""]];
  if (![scanner scanHexInt: &rgb])
    [NSException raise: NSInvalidArgumentException
                format: @"%@ is not a color", hex];
  return [NSColor colorWithCalibratedRed: ((rgb >> 16) & 0xFF) / 255.0
                                   green: ((rgb >> 8) & 0xFF) / 255.0
                                    blue: (rgb & 0xFF) / 255.0
                                   alpha: 1.0];
}

+ (NSAttributedString *)timecode:(NSString *)text font:(NSFont *)font
{
  NSDictionary *attributes = @{ NSFontAttributeName: font };
  CGFloat widths[10];
  CGFloat widest = 0.0;
  for (int digit = 0; digit < 10; digit++)
    {
      widths[digit] = [[NSString stringWithFormat: @"%d", digit]
                        sizeWithAttributes: attributes].width;
      widest = MAX(widest, widths[digit]);
    }

  NSMutableAttributedString *result = [[[NSMutableAttributedString alloc]
    initWithString: text attributes: attributes] autorelease];
  for (NSUInteger i = 0; i < [text length]; i++)
    {
      unichar c = [text characterAtIndex: i];
      if (c >= '0' && c <= '9')
        {
          [result addAttribute: NSKernAttributeName
                         value: @(widest - widths[c - '0'])
                         range: NSMakeRange(i, 1)];
        }
    }
  return result;
}

@end
