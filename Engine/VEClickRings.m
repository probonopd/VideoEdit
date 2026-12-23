/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClickRings.h"
#import "VEClip+Keystrokes.h"
#import "VEEffect.h"
#import "VEInputEvents.h"

#include <math.h>

/* A ring appears with the click, opens within the first part of this and
 * fades. */
static const double kRingSeconds = 0.7;

@implementation VEClickRings

+ (NSString *)timecode:(double)seconds
{
  long hundredths = lround(MAX(0.0, seconds) * 100.0);
  return [NSString stringWithFormat: @"%ld:%02ld:%02ld.%02ld",
    hundredths / 360000, hundredths / 6000 % 60, hundredths / 100 % 60,
    hundredths % 100];
}

/* A circle in eighths of a pixel, drawn from four curves; the other way
 * round it is a hole in a larger one. No number is negative, since a shape
 * is placed by the middle of what it covers. */
+ (NSString *)circle:(double)radius around:(double)middle hole:(BOOL)hole
{
  int c = (int)lround(middle * 8.0), r = (int)lround(radius * 8.0);
  int k = (int)lround(radius * 8.0 * 0.5523), d = hole ? -1 : 1;
  return [NSString stringWithFormat:
    @"m %d %d b %d %d %d %d %d %d b %d %d %d %d %d %d "
    @"b %d %d %d %d %d %d b %d %d %d %d %d %d",
    c + r, c,
    c + r, c + d * k, c + k, c + d * r, c, c + d * r,
    c - k, c + d * r, c - r, c + d * k, c - r, c,
    c - r, c - d * k, c - k, c - d * r, c, c - d * r,
    c + k, c - d * r, c + r, c - d * k, c + r, c];
}

/* Blue, green and red in hexadecimal, as the format wants it. */
+ (NSString *)colorForHue:(double)hue
{
  double h = fmod(MAX(0.0, hue), 360.0) / 60.0;
  double (^part)(double) = ^double(double shift) {
    double k = fmod(shift + h, 6.0);
    return 1.0 - MAX(0.0, MIN(MIN(k, 4.0 - k), 1.0));
  };
  return [NSString stringWithFormat: @"%02X%02X%02X",
    (int)lround(part(1.0) * 255.0), (int)lround(part(3.0) * 255.0),
    (int)lround(part(5.0) * 255.0)];
}

+ (NSString *)scriptForClip:(VEClip *)clip
                     events:(VEInputEvents *)events
                     effect:(VEEffect *)effect
{
  NSSize size = events.pictureSize;
  double radius =
    size.height * [effect valueForParameterNamed: @"size"] / 200.0;
  int alpha = (int)lround(
    (1.0 - MIN(1.0, MAX(0.0, [effect valueForParameterNamed: @"opacity"])))
    * 255.0);
  NSString *shape = [NSString stringWithFormat: @"%@ %@",
    [self circle: radius around: radius hole: NO],
    [self circle: radius * 0.8 around: radius hole: YES]];
  NSString *color =
    [self colorForHue: [effect valueForParameterNamed: @"hue"]];

  NSMutableString *lines = [NSMutableString string];
  for (VEInputEvent *click in [events clicks])
    {
      double time = [clip timelineTimeAtSourceTime: click.time];
      if (isnan(time))
        continue;
      time -= clip.timelineStart;
      [lines appendFormat:
        @"Dialogue: 0,%@,%@,R,,0,0,0,,{\\an5\\pos(%d,%d)\\p4\\1c&H%@&"
        @"\\1a&H%02X&\\fscx40\\fscy40\\t(0,180,\\fscx100\\fscy100)"
        @"\\fad(0,350)}%@{\\p0}\n",
        [self timecode: time], [self timecode: time + kRingSeconds],
        (int)lround(click.x), (int)lround(click.y), color, alpha, shape];
    }
  if ([lines length] == 0)
    return nil;
  return [NSString stringWithFormat:
    @"[Script Info]\nScriptType: v4.00+\nPlayResX: %.0f\nPlayResY: %.0f\n"
    @"WrapStyle: 2\nScaledBorderAndShadow: yes\n\n[V4+ Styles]\n"
    @"Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, "
    @"OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, "
    @"ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, "
    @"MarginL, MarginR, MarginV, Encoding\n"
    @"Style: R,Sans,20,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,"
    @"100,100,0,0,1,0,0,7,0,0,0,1\n\n[Events]\n"
    @"Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, "
    @"Effect, Text\n%@", size.width, size.height, lines];
}

@end
