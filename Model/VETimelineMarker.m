/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimelineMarker.h"

@implementation VETimelineMarker

+ (instancetype)markerWithTime:(double)time label:(NSString *)label color:(NSColor *)color
{
  VETimelineMarker *marker = [[self alloc] init];
  marker.time = time;
  if (label != nil)
    marker.label = label;
  if (color != nil)
    marker.color = color;
  return marker;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      /* Through the properties, so that what the marker keeps is what it
       * releases in -dealloc. */
      _time = 0.0;
      self.label = @"";
      self.color = [NSColor colorWithCalibratedRed: 0.9
                                             green: 0.6
                                              blue: 0.0
                                             alpha: 1.0];
      self.uniqueID = [[NSUUID UUID] UUIDString];
    }
  return self;
}

- (void)dealloc
{
  [_label release];
  [_color release];
  [_uniqueID release];
  [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone
{
  VETimelineMarker *copy = [[VETimelineMarker allocWithZone: zone] init];
  copy.time = self.time;
  copy.label = self.label;
  copy.color = self.color;
  copy.uniqueID = [[NSUUID UUID] UUIDString];
  return copy;
}

- (NSDictionary *)serializedRepresentation
{
  NSString *colorHex = nil;
  CGFloat r, g, b, a;
  NSColor *rgb = [self.color colorUsingColorSpaceName: NSDeviceRGBColorSpace];
  if (rgb != nil)
    {
      [rgb getRed: &r green: &g blue: &b alpha: &a];
      colorHex = [NSString stringWithFormat: @"#%02X%02X%02X",
                  (unsigned)(r * 255), (unsigned)(g * 255), (unsigned)(b * 255)];
    }
  return @{
    @"time": @(self.time),
    @"label": self.label ?: @"",
    @"color": colorHex ?: @"#E69900",
    @"uniqueID": self.uniqueID ?: @""
  };
}

+ (instancetype)markerWithSerializedRepresentation:(NSDictionary *)dict
{
  if (dict == nil)
    return nil;
  VETimelineMarker *marker = [[self alloc] init];
  marker.time = [dict[@"time"] doubleValue];
  marker.label = dict[@"label"];
  marker.uniqueID = dict[@"uniqueID"];

  NSString *colorHex = dict[@"color"];
  if ([colorHex length] == 7 && [colorHex hasPrefix: @"#"])
    {
      unsigned int rgb;
      NSScanner *scanner = [NSScanner scannerWithString: [colorHex substringFromIndex: 1]];
      if ([scanner scanHexInt: &rgb])
        {
          CGFloat r = ((rgb >> 16) & 0xFF) / 255.0;
          CGFloat g = ((rgb >> 8) & 0xFF) / 255.0;
          CGFloat b = (rgb & 0xFF) / 255.0;
          marker.color = [NSColor colorWithCalibratedRed: r green: g blue: b alpha: 1.0];
        }
    }
  if (marker.color == nil)
    marker.color = [NSColor colorWithCalibratedRed: 0.9 green: 0.6 blue: 0.0 alpha: 1.0];
  if (marker.uniqueID == nil)
    marker.uniqueID = [[NSUUID UUID] UUIDString];
  return marker;
}

@end
