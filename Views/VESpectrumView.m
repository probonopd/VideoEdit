/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpectrumView.h"

@implementation VESpectrumView
{
@private
  NSInteger _bandCount;
  CGFloat _barSpacing;
  CGFloat _barCornerRadius;
  NSColor *_barColor;
  NSColor *_backgroundColor;
  NSArray<NSNumber *> *_bands;
}

- (instancetype)initWithBandCount:(NSInteger)bandCount
{
  self = [super initWithFrame: NSZeroRect];
  if (self)
    {
      _bandCount = bandCount;
      _barSpacing = 2.0;
      _barCornerRadius = 1.5;
      _barColor = [[NSColor colorWithCalibratedRed: 0.2 green: 0.8 blue: 0.4 alpha: 1.0] retain];
      _backgroundColor = [[NSColor colorWithCalibratedWhite: 0.1 alpha: 0.7] retain];
      NSMutableArray *initialBands = [NSMutableArray arrayWithCapacity: bandCount];
      for (NSInteger i = 0; i < bandCount; i++)
        [initialBands addObject: @(0.0)];
      _bands = [initialBands copy];
    }
  return self;
}

- (void)dealloc
{
  [_barColor release];
  [_backgroundColor release];
  [_bands release];
  [super dealloc];
}

- (void)setBarColor:(NSColor *)barColor
{
  if (_barColor == barColor)
    return;
  [_barColor release];
  _barColor = [barColor retain];
  [self setNeedsDisplay: YES];
}

- (NSColor *)barColor
{
  return _barColor;
}

- (void)setBackgroundColor:(NSColor *)backgroundColor
{
  if (_backgroundColor == backgroundColor)
    return;
  [_backgroundColor release];
  _backgroundColor = [backgroundColor retain];
  [self setNeedsDisplay: YES];
}

- (NSColor *)backgroundColor
{
  return _backgroundColor;
}

- (void)updateFrequencyBands:(NSArray<NSNumber *> *)bands
{
  if (!bands || bands.count == 0)
    return;
  NSInteger count = MIN(bands.count, _bandCount);
  NSMutableArray *normalized = [NSMutableArray arrayWithCapacity: _bandCount];
  for (NSInteger i = 0; i < _bandCount; i++)
    {
      if (i < count)
        {
          double val = [bands[i] doubleValue];
          normalized[i] = @(val);
        }
      else
        normalized[i] = @(0.0);
    }
  NSArray *old = _bands;
  _bands = [normalized copy];
  [old release];
  [self setNeedsDisplay: YES];
}

- (BOOL)isOpaque
{
  return YES;
}

- (void)drawRect:(NSRect)dirtyRect
{
  (void)dirtyRect;
  NSRect bounds = [self bounds];

  [_backgroundColor setFill];
  NSRectFill(bounds);

  if (_bandCount <= 0)
    return;

  CGFloat totalSpacing = _barSpacing * (_bandCount - 1);
  CGFloat barWidth = floor((bounds.size.width - totalSpacing) / _bandCount);
  if (barWidth < 1.0)
    barWidth = 1.0;

  barWidth = MIN(barWidth, 20.0);

  CGFloat maxBarHeight = bounds.size.height - 4.0;

  for (NSInteger i = 0; i < _bandCount; i++)
    {
      double normalizedValue = [_bands[i] doubleValue];
      double clampedValue = normalizedValue;
      if (clampedValue < 0.0)
        clampedValue = 0.0;
      if (clampedValue > 1.0)
        clampedValue = 1.0;

      CGFloat barHeight = (CGFloat)(clampedValue * maxBarHeight);
      if (barHeight < 1.0)
        barHeight = 1.0;

      CGFloat x = (CGFloat)i * (barWidth + _barSpacing);
      x += (bounds.size.width - (_bandCount * barWidth + totalSpacing)) / 2.0;

      NSRect barRect = NSMakeRect(x,
                                  2.0,
                                  barWidth,
                                  barHeight);

      NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect: barRect
                                                         xRadius: _barCornerRadius
                                                         yRadius: _barCornerRadius];
      [_barColor setFill];
      [path fill];
    }
}

@end
