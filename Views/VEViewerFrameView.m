/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEViewerFrameView.h"
#import "VESpectrumView.h"

enum { kVESpectrumBandCount = 16 };

@implementation VEViewerFrameView
{
  NSImage *_frameImage;
  VESpectrumView *_spectrumView;
  VESafeAreaMode _safeAreaMode;
  __unsafe_unretained id _keyTarget;
}

@synthesize keyTarget = _keyTarget;

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self)
    {
      _spectrumView = [[VESpectrumView alloc] initWithBandCount: kVESpectrumBandCount];
      [_spectrumView setAutoresizingMask: NSViewWidthSizable];
      [self addSubview: _spectrumView];
      [_spectrumView release];
      _safeAreaMode = VESafeAreaModeOff;
    }
  return self;
}

- (void)setFrameImage:(NSImage *)image
{
  if (_frameImage == image)
    return;
  [_frameImage release];
  _frameImage = [image retain];
  [self setNeedsDisplay: YES];
}

- (NSImage *)frameImage
{
  return _frameImage;
}

- (VESpectrumView *)spectrumView
{
  return _spectrumView;
}

- (VESafeAreaMode)safeAreaMode
{
  return _safeAreaMode;
}

- (void)setSafeAreaMode:(VESafeAreaMode)mode
{
  if (_safeAreaMode == mode)
    return;
  _safeAreaMode = mode;
  [self setNeedsDisplay: YES];
}

- (void)updateFrequencyBands:(NSArray<NSNumber *> *)bands
{
  [_spectrumView updateFrequencyBands: bands];
}

- (void)layout
{
  NSRect bounds = [self bounds];
  CGFloat spectrumHeight = 48.0;
  if (bounds.size.height > 120.0)
    spectrumHeight = 56.0;

  NSRect spectrumFrame = NSMakeRect(0.0, 0.0, bounds.size.width, spectrumHeight);
  [_spectrumView setFrame: spectrumFrame];

  [super layout];
}

/* Arrow keys single-step through frames while the viewer has focus; the
 * non-arrow keys fall through to the input chain. */
- (BOOL)acceptsFirstResponder
{
  return YES;
}

- (BOOL)acceptsFirstResponderForEvent:(NSEvent *)event
{
  return YES;
}

- (void)keyDown:(NSEvent *)event
{
  if (_keyTarget)
    {
      NSString *chars = [event charactersIgnoringModifiers];
      if ([chars length] == 1)
        {
          unichar c = [chars characterAtIndex: 0];
          if (c == NSLeftArrowFunctionKey)
            {
              [NSApp sendAction: @selector(stepBackward:) to: _keyTarget from: self];
              return;
            }
          if (c == NSRightArrowFunctionKey)
            {
              [NSApp sendAction: @selector(stepForward:) to: _keyTarget from: self];
              return;
            }
        }
    }
  [super keyDown: event];
}

/* Clicking the picture makes us first responder so arrows work without
 * tabbing to the frame view first. */
- (BOOL)needsPanelToBecomeKey
{
  return NO;
}

- (BOOL)isOpaque
{
  return YES;
}

- (void)drawRect:(NSRect)dirtyRect
{
  (void)dirtyRect;
  [[NSColor blackColor] setFill];
  NSRectFill([self bounds]);

  if (_frameImage == nil || ![_frameImage size].width || ![_frameImage size].height)
    return;

  NSSize imageSize = [_frameImage size];
  NSRect bounds = [self bounds];

  /* Center the picture in the FULL frame. The spectrum strip below is a
   * translucent overlay (a subview), so it must not reserve space here -
   * reserving it would push the picture above the true vertical center. */
  NSRect videoRect = bounds;

  CGFloat scale = MIN(videoRect.size.width / imageSize.width,
                      videoRect.size.height / imageSize.height);
  NSSize drawSize = NSMakeSize(imageSize.width * scale, imageSize.height * scale);
  NSRect frameRect = NSMakeRect((videoRect.size.width - drawSize.width) / 2.0,
                                videoRect.origin.y + (videoRect.size.height - drawSize.height) / 2.0,
                                drawSize.width, drawSize.height);

  [_frameImage drawInRect: frameRect
		  fromRect: NSZeroRect
		operation: NSCompositeSourceOver
		 fraction: 1.0
	   respectFlipped: NO
		    hints: nil];

  if (_safeAreaMode != VESafeAreaModeOff && frameRect.size.width > 0 && frameRect.size.height > 0)
    {
      CGFloat actionOuter, actionInner, titleOuter, titleInner;
      if (_safeAreaMode == VESafeAreaModeBroadcast)
        {
          actionOuter = 0.90;
          actionInner = 0.93;
          titleOuter = 0.80;
          titleInner = 0.85;
        }
      else
        {
          actionOuter = 0.93;
          actionInner = 0.93;
          titleOuter = 0.85;
          titleInner = 0.85;
        }

      CGFloat halfW = frameRect.size.width / 2.0;
      CGFloat halfH = frameRect.size.height / 2.0;

      NSBezierPath *path = [NSBezierPath bezierPath];
      path.lineWidth = 1.0;

      [[NSColor colorWithRed:1.0 green:0.0 blue:0.0 alpha:0.6] setStroke];
      [path removeAllPoints];
      [path appendBezierPathWithRect: NSMakeRect(
        frameRect.origin.x + halfW * (1.0 - actionOuter),
        frameRect.origin.y + halfH * (1.0 - actionOuter),
        frameRect.size.width * actionOuter,
        frameRect.size.height * actionOuter)];
      [path stroke];

      [[NSColor colorWithRed:0.0 green:0.8 blue:0.0 alpha:0.6] setStroke];
      [path removeAllPoints];
      [path appendBezierPathWithRect: NSMakeRect(
        frameRect.origin.x + halfW * (1.0 - titleOuter),
        frameRect.origin.y + halfH * (1.0 - titleOuter),
        frameRect.size.width * titleOuter,
        frameRect.size.height * titleOuter)];
      [path stroke];

      if (_safeAreaMode == VESafeAreaModeBroadcast)
        {
          [[NSColor colorWithRed:1.0 green:0.0 blue:0.0 alpha:0.3] setStroke];
          [path removeAllPoints];
          [path appendBezierPathWithRect: NSMakeRect(
            frameRect.origin.x + halfW * (1.0 - actionInner),
            frameRect.origin.y + halfH * (1.0 - actionInner),
            frameRect.size.width * actionInner,
            frameRect.size.height * actionInner)];
          [path stroke];

          [[NSColor colorWithRed:0.0 green:0.8 blue:0.0 alpha:0.3] setStroke];
          [path removeAllPoints];
          [path appendBezierPathWithRect: NSMakeRect(
            frameRect.origin.x + halfW * (1.0 - titleInner),
            frameRect.origin.y + halfH * (1.0 - titleInner),
            frameRect.size.width * titleInner,
            frameRect.size.height * titleInner)];
          [path stroke];
        }
    }
}

- (void)dealloc
{
  [_frameImage release];
  [super dealloc];
}

@end