/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VERulerView.h"

static NSString * const kRulerFontName = @"Helvetica";
static const CGFloat kRulerHeight = 26.0;

@implementation VERulerView

@synthesize delegate = _delegate;

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil)
    _layout = nil;
  return self;
}

- (void)dealloc
{
  [_layout release];
  [super dealloc];
}

- (BOOL)isFlipped
{
  return YES;                   // ruler drawing reads top-down
}

#pragma mark - Drawing

- (void)drawRect:(NSRect)dirtyRect
{
  (void)dirtyRect;
  NSRect bounds = self.bounds;
  [[NSColor colorWithCalibratedWhite: 0.93 alpha: 1.0] setFill];
  NSRectFill(bounds);

  if (_layout == nil)
    return;

  double pps = _layout.pixelsPerSecond;
  double step = [_layout rulerTickInterval];
  CGFloat minorStep = (CGFloat) (step * pps / 5.0);
  if (minorStep < 4.0)
    minorStep = 0.0;            // too dense to be useful at far zoom-out

  /* Draw only the visible time window: iterating the full duration at
   * high zoom would mean thousands of ticks (SPEC 33). */
  CGFloat x0 = bounds.origin.x;
  CGFloat x1 = bounds.origin.x + bounds.size.width;
  double t0 = [_layout timeForX:x0];
  double tick0 = floor(t0 / step) * step;

  NSDictionary *labelAttrs = @{
    NSFontAttributeName: [NSFont fontWithName:kRulerFontName size:9],
    NSForegroundColorAttributeName:
      [NSColor colorWithCalibratedWhite: 0.25 alpha: 1.0]
  };

  for (double t = tick0; [_layout xForTime:t] <= x1; t += step)
    {
      CGFloat x = [_layout xForTime:t];
      if (x < x0 - 1.0)
        continue;

      [[NSColor colorWithCalibratedWhite: 0.55 alpha: 1.0] setStroke];
      NSRect line = NSMakeRect(x, 12, 1, kRulerHeight - 12);
      NSRectFill(line);

      NSInteger total = (NSInteger) (t + 0.0005);
      NSString *label;
      if (total >= 3600)
        label = [NSString stringWithFormat: @"%ld:%02ld:%02ld",
                          (long) total / 3600, (long) (total / 60) % 60,
                          (long) total % 60];
      else
        label = [NSString stringWithFormat: @"%ld:%02ld",
                          (long) total / 60, (long) total % 60];
      [label drawAtPoint: NSMakePoint(x + 3, 12)
          withAttributes: labelAttrs];

      if (minorStep > 0.0)
        {
          [[NSColor colorWithCalibratedWhite: 0.72 alpha: 1.0] setStroke];
          for (NSInteger i = 1; i < 5; i++)
            {
              CGFloat mx = x + minorStep * i;
              if (mx < x0 || mx > x1)
                continue;
              NSRect minor = NSMakeRect(mx, 18, 1, kRulerHeight - 18);
              NSRectFill(minor);
            }
        }
    }

  [self drawPlayheadMarker];
}

- (void)drawPlayheadMarker
{
  CGFloat x = [_layout xForTime:_playheadTime];
  NSRect bounds = self.bounds;
  if (x < bounds.origin.x - 8 || x > bounds.origin.x + bounds.size.width + 8)
    return;

  [[NSColor colorWithCalibratedRed: 0.85 green: 0.15 blue: 0.1 alpha: 1.0]
    setFill];
  NSBezierPath *marker = [NSBezierPath bezierPath];
  [marker moveToPoint: NSMakePoint(x - 5, 0)];
  [marker lineToPoint: NSMakePoint(x + 5, 0)];
  [marker lineToPoint: NSMakePoint(x, 8)];
  [marker closePath];
  [marker fill];

  NSRect line = NSMakeRect(x, 0, 1, kRulerHeight);
  NSRectFill(line);
}

#pragma mark - Scrubbing

- (void)mouseDown:(NSEvent *)event
{
  [self scrubWithEvent: event];
}

- (void)mouseDragged:(NSEvent *)event
{
  [self scrubWithEvent: event];
}

- (void)scrubWithEvent:(NSEvent *)event
{
  if (_layout == nil)
    return;
  NSPoint p = [self convertPoint: event.locationInWindow fromView: nil];
  double t = [_layout timeForX:p.x];
  if (t < 0.0)
    t = 0.0;
  if (_delegate
      && [_delegate respondsToSelector: @selector(rulerView:
                                            requestPlayheadAtTime:)])
    [_delegate rulerView: self requestPlayheadAtTime: t];
}

@end
