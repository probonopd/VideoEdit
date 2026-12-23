/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VELevelMeterView.h"

#include <math.h>

static const double kLowest = -60.0;
static const double kYellow = -12.0;
static const double kRed = -3.0;
static const NSTimeInterval kHoldSeconds = 1.0;

@implementation VELevelMeterView
{
  double _lit;
  double _held;
  NSTimeInterval _heldSince;
  NSString *_message;
}

@synthesize lit = _lit;
@synthesize message = _message;

- (void)dealloc
{
  [_message release];
  [super dealloc];
}

- (void)setMessage:(NSString *)message
{
  if (message == _message || [message isEqualToString: _message])
    return;
  [_message release];
  _message = [message copy];
  [self setNeedsDisplay: YES];
}

+ (double)partForLevel:(double)level
{
  if (isnan(level) || level <= kLowest)
    return 0.0;
  return MIN(1.0, 1.0 - level / kLowest);
}

- (void)showLevel:(double)level
{
  double part = [VELevelMeterView partForLevel: level];
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  /* Falls slowly enough to be read. */
  double lit = MAX(part, _lit - 0.08);
  double held = _held;
  if (lit >= _held || now - _heldSince > kHoldSeconds)
    {
      held = lit;
      _heldSince = now;
    }
  if (lit == _lit && held == _held)
    return;
  _lit = lit;
  _held = held;
  [self setNeedsDisplay: YES];
}

- (void)clear
{
  _lit = _held = 0.0;
  [self setNeedsDisplay: YES];
}

- (BOOL)isOpaque
{
  return YES;
}

- (void)drawRect:(NSRect)dirty
{
  (void)dirty;
  NSRect bar = [self bounds];
  if (_message != nil)
    {
      [[NSColor windowBackgroundColor] set];
      NSRectFill(bar);
      NSDictionary *attributes = @{
        NSFontAttributeName: [NSFont systemFontOfSize: 11.0],
        NSForegroundColorAttributeName: [NSColor disabledControlTextColor] };
      NSSize size = [_message sizeWithAttributes: attributes];
      [_message drawAtPoint: NSMakePoint(NSMinX(bar),
          NSMidY(bar) - size.height / 2.0) withAttributes: attributes];
      return;
    }
  [[NSColor colorWithCalibratedWhite: 0.45 alpha: 1.0] set];
  NSRectFill(bar);
  bar = NSInsetRect(bar, 1.0, 1.0);
  [[NSColor colorWithCalibratedWhite: 0.18 alpha: 1.0] set];
  NSRectFill(bar);

  double yellow = [VELevelMeterView partForLevel: kYellow];
  double red = [VELevelMeterView partForLevel: kRed];
  NSArray<NSColor *> *colors = @[
    [NSColor colorWithCalibratedRed: 0.25 green: 0.75 blue: 0.3 alpha: 1.0],
    [NSColor colorWithCalibratedRed: 0.95 green: 0.8 blue: 0.2 alpha: 1.0],
    [NSColor colorWithCalibratedRed: 0.9 green: 0.25 blue: 0.2 alpha: 1.0]
  ];
  const double borders[] = { 0.0, yellow, red, 1.0 };
  for (int i = 0; i < 3; i++)
    {
      double end = MIN(_lit, borders[i + 1]);
      if (end > borders[i])
        {
          [colors[i] set];
          NSRectFill(NSMakeRect(NSMinX(bar) + borders[i] * NSWidth(bar),
                                NSMinY(bar),
                                (end - borders[i]) * NSWidth(bar),
                                NSHeight(bar)));
        }
      if (_held > borders[i] && _held <= borders[i + 1])
        {
          [colors[i] set];
          NSRectFill(NSMakeRect(NSMinX(bar)
                                  + MAX(0.0, _held * NSWidth(bar) - 2.0),
                                NSMinY(bar), 2.0, NSHeight(bar)));
        }
    }
}

@end
