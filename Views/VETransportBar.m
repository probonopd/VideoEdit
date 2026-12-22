/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETransportBar.h"

/* Thin scrubber drawn as rounded translucent track + blue progress fill +
 * small handle. A plain NSView on purpose: storing target/action on an
 * NSCell-based NSControl would raise (bare cells reject setTarget:). */
@implementation VETransportBar
{
  double _minValue;
  double _maxValue;
  double _doubleValue;
  id _target;
  SEL _action;
  BOOL _enabled;
}

@synthesize minValue = _minValue;
@synthesize maxValue = _maxValue;
@synthesize doubleValue = _doubleValue;
@synthesize target = _target;
@synthesize action = _action;
@synthesize enabled = _enabled;

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self)
    {
      _minValue = 0.0;
      _maxValue = 1.0;
      _enabled = YES;
    }
  return self;
}

/* The knob is drawn from these, so each shows at once. */
- (void)setMinValue:(double)value
{
  _minValue = value;
  [self setNeedsDisplay: YES];
}

- (void)setMaxValue:(double)value
{
  _maxValue = value;
  [self setNeedsDisplay: YES];
}

- (void)setDoubleValue:(double)value
{
  _doubleValue = value;
  [self setNeedsDisplay: YES];
}

- (void)setValueFromPoint:(NSPoint)point
{
  NSRect bounds = [self bounds];
  if (bounds.size.width <= 0.0)
    return;
  double fraction = (point.x - bounds.origin.x) / bounds.size.width;
  fraction = MIN(MAX(fraction, 0.0), 1.0);
  double span = _maxValue - _minValue;
  _doubleValue = _minValue + span * fraction;
  if (_target && _action)
    [NSApp sendAction: _action to: _target from: self];
  [self setNeedsDisplay: YES];
}

- (void)mouseDown:(NSEvent *)event
{
  if (!_enabled)
    return;
  NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
  [self setValueFromPoint: point];
}

- (void)mouseDragged:(NSEvent *)event
{
  if (!_enabled)
    return;
  NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
  [self setValueFromPoint: point];
}

- (void)viewDidMoveToWindow
{
  /* Nothing to do; subviews keep frames across fullscreen swaps. */
}

- (BOOL)isOpaque
{
  return NO;
}

- (void)drawRect:(NSRect)dirtyRect
{
  (void)dirtyRect;
  NSRect bounds = [self bounds];
  if (bounds.size.width <= 0.0 || bounds.size.height <= 0.0)
    return;

  CGFloat trackHeight = 4.0;
  CGFloat knobRadius = 6.0;
  NSRect barRect = NSMakeRect(knobRadius,
                              (bounds.size.height - trackHeight) / 2.0,
                              bounds.size.width - 2.0 * knobRadius,
                              trackHeight);
  if (barRect.size.width < 1.0)
    return;

  double fraction = 0.0;
  if (_maxValue > _minValue)
    fraction = (_doubleValue - _minValue) / (_maxValue - _minValue);
  fraction = MIN(MAX(fraction, 0.0), 1.0);

  /* Track: darker translucent base over the video. */
  NSBezierPath *trackPath =
    [NSBezierPath bezierPathWithRoundedRect: barRect
                                    xRadius: trackHeight / 2.0
                                    yRadius: trackHeight / 2.0];
  [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.55] setFill];
  [trackPath fill];

  /* Played portion up to the value. */
  NSRect playedRect = barRect;
  playedRect.size.width *= fraction;
  if (playedRect.size.width > 0.0)
    {
      NSBezierPath *playedPath =
        [NSBezierPath bezierPathWithRoundedRect: playedRect
                                        xRadius: trackHeight / 2.0
                                        yRadius: trackHeight / 2.0];
      [[NSColor colorWithCalibratedRed: 0.16 green: 0.52 blue: 0.98 alpha: 1.0]
        setFill];
      [playedPath fill];
    }

  /* Handle knob at the current position. */
  CGFloat knobCenterX = barRect.origin.x + barRect.size.width * fraction;
  CGFloat knobCenterY = bounds.size.height / 2.0;
  NSRect knobRect = NSMakeRect(knobCenterX - knobRadius,
                               knobCenterY - knobRadius,
                               knobRadius * 2.0, knobRadius * 2.0);
  NSBezierPath *knobPath = [NSBezierPath bezierPathWithOvalInRect: knobRect];
  [[NSColor whiteColor] setFill];
  [knobPath fill];
  [[NSColor colorWithCalibratedWhite: 0.2 alpha: 0.9] setStroke];
  knobPath.lineWidth = 1.5;
  [knobPath stroke];
}

@end