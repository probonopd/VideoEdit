/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECaptureButton.h"

#include <math.h>

/* Below this height there is room for one line only. */
static const CGFloat kPlateHeight = 120.0;
/* What the drawing of the plate is measured in; it is scaled to its size. */
static const CGFloat kDrawnHeight = 250.0;

@implementation VECaptureButton
{
  BOOL _plain;
}

@synthesize time = _time;
@synthesize paused = _paused;
@synthesize number = _number;
@synthesize shortcut = _shortcut;
@synthesize ink = _ink;

+ (instancetype)buttonWithTitle:(NSString *)title target:(id)target
                         action:(SEL)action
{
  VECaptureButton *button =
    [[[self alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];
  [button setButtonType: NSMomentaryPushInButton];
  [button setBordered: NO];
  [button setTitle: title];
  [button setTarget: target];
  [button setAction: action];
  return button;
}

+ (instancetype)stopButtonWithTarget:(id)target action:(SEL)action
{
  return [self buttonWithTitle: _(@"Stop") target: target action: action];
}

+ (instancetype)plainButtonWithTitle:(NSString *)title
                              target:(id)target action:(SEL)action
{
  VECaptureButton *button =
    [self buttonWithTitle: title target: target action: action];
  button->_plain = YES;
  button.ink = [NSColor blackColor];
  return button;
}

- (void)dealloc
{
  [_time release];
  [_number release];
  [_shortcut release];
  [_ink release];
  [super dealloc];
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  (void)event;
  return YES;
}

- (void)setTime:(NSString *)time
{
  if (time == _time || [time isEqualToString: _time])
    return;
  [_time release];
  _time = [time copy];
  [self setNeedsDisplay: YES];
}

- (void)setNumber:(NSString *)number
{
  if (number == _number || [number isEqualToString: _number])
    return;
  [_number release];
  _number = [number copy];
  [self setNeedsDisplay: YES];
}

- (void)setPaused:(BOOL)paused
{
  if (paused == _paused)
    return;
  _paused = paused;
  [self setNeedsDisplay: YES];
}

- (NSDictionary *)attributesOfSize:(CGFloat)size bold:(BOOL)bold
{
  NSColor *color = _plain ? _ink
    : _paused ? [NSColor blackColor] : [NSColor whiteColor];
  return @{ NSFontAttributeName: bold ? [NSFont boldSystemFontOfSize: size]
                                      : [NSFont systemFontOfSize: size],
            NSForegroundColorAttributeName: color };
}

/* The size of the letters in a line of a height. */
static CGFloat LetterSize(CGFloat height)
{
  return MIN(13.0, floor(height * 0.58));
}

- (NSString *)lineWithTime:(NSString *)time paused:(BOOL)paused
{
  if (time == nil)
    return [self title];
  return paused
    ? [NSString stringWithFormat: _(@"%1$@  Paused %2$@"), [self title], time]
    : [NSString stringWithFormat: @"%@  %@", [self title], time];
}

- (CGFloat)widthForHeight:(CGFloat)height
{
  CGFloat width = 0.0;
  if (_plain)
    {
      NSDictionary *style = [self attributesOfSize: LetterSize(height) - 1.0
                                              bold: NO];
      for (NSString *title in @[ _(@"Pause"), _(@"Resume") ])
        width = MAX(width, [title sizeWithAttributes: style].width);
      return ceil(width + height * 0.7);
    }
  NSDictionary *style = [self attributesOfSize: LetterSize(height) bold: YES];
  for (NSNumber *paused in @[ @NO, @YES ])
    width = MAX(width, [[self lineWithTime: @"00:00:00"
                                    paused: [paused boolValue]]
                         sizeWithAttributes: style].width);
  return ceil(width + height * 1.5);
}

- (void)drawLine:(NSString *)line size:(CGFloat)size bold:(BOOL)bold
         atMiddle:(CGFloat)middle
{
  NSDictionary *style = [self attributesOfSize: size bold: bold];
  NSSize needed = [line sizeWithAttributes: style];
  CGFloat widest = NSWidth([self bounds]) * 0.92;
  if (needed.width > widest)
    {
      style = [self attributesOfSize: floor(size * widest / needed.width)
                                bold: bold];
      needed = [line sizeWithAttributes: style];
    }
  [line drawAtPoint: NSMakePoint(NSMidX([self bounds]) - needed.width / 2.0,
                                 middle - needed.height / 2.0)
     withAttributes: style];
}

/* From the top of the plate, whichever way the view counts. */
- (CGFloat)middleOf:(CGFloat)fromTop
{
  CGFloat part = NSHeight([self bounds]) / kDrawnHeight;
  return ([self isFlipped] ? fromTop : kDrawnHeight - fromTop) * part;
}

- (void)drawPlate
{
  CGFloat part = NSHeight([self bounds]) / kDrawnHeight;
  [self drawLine: _number size: 96.0 * part bold: YES
        atMiddle: [self middleOf: 75.0]];
  [self drawLine: _(@"Stop Recording") size: 32.0 * part bold: YES
        atMiddle: [self middleOf: 160.0]];
  [self drawLine: [NSString stringWithFormat: _(@"or press %@"), _shortcut]
            size: 24.0 * part bold: NO atMiddle: [self middleOf: 208.0]];
}

- (void)drawSignAndLine
{
  NSRect bounds = [self bounds];
  CGFloat height = NSHeight(bounds);
  NSDictionary *style =
    [self attributesOfSize: height > 24.0 ? floor(height * 0.4)
                                          : LetterSize(height)
                      bold: YES];
  NSString *line = [self lineWithTime: _time paused: _paused];
  NSSize text = [line sizeWithAttributes: style];
  CGFloat sign = floor(height * 0.4), gap = floor(height * 0.3);
  CGFloat x = NSMidX(bounds) - (sign + gap + text.width) / 2.0;
  [(NSColor *)style[NSForegroundColorAttributeName] set];
  NSRectFill(NSMakeRect(floor(x), floor(NSMidY(bounds) - sign / 2.0), sign,
                        sign));
  [line drawAtPoint: NSMakePoint(floor(x + sign + gap),
                                 NSMidY(bounds) - text.height / 2.0)
     withAttributes: style];
}

+ (CGFloat)radiusForHeight:(CGFloat)height
{
  return MIN(24.0, height * 0.25);
}

- (void)drawRect:(NSRect)dirty
{
  (void)dirty;
  NSRect shape = NSInsetRect([self bounds], 0.5, 0.5);
  CGFloat radius = [VECaptureButton radiusForHeight: NSHeight(shape)];
  BOOL pressed = [[self cell] isHighlighted];
  NSBezierPath *path =
    [NSBezierPath bezierPathWithRoundedRect: shape xRadius: radius
                                    yRadius: radius];
  if (_plain)
    {
      if (pressed)
        {
          [[_ink colorWithAlphaComponent: 0.25] set];
          [path fill];
        }
      [[_ink colorWithAlphaComponent: 0.6] set];
      [path stroke];
      [self drawLine: [self title]
                size: LetterSize(NSHeight([self bounds])) - 1.0 bold: NO
            atMiddle: NSMidY([self bounds])];
      return;
    }
  NSColor *color = _paused
    ? [NSColor colorWithCalibratedRed: 1.0 green: 0.78 blue: 0.1 alpha: 1.0]
    : [NSColor colorWithCalibratedRed: 0.85 green: 0.1 blue: 0.12 alpha: 1.0];
  if (pressed)
    color = [color blendedColorWithFraction: 0.3
                                    ofColor: [NSColor blackColor]];
  [color set];
  /* The plate is a window of its own, which has round corners itself. */
  if ([[self window] contentView] == self)
    NSRectFill([self bounds]);
  else
    [path fill];
  if (_number != nil && NSHeight([self bounds]) >= kPlateHeight)
    [self drawPlate];
  else
    [self drawSignAndLine];
}

@end
