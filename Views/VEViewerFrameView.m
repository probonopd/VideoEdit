/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEViewerFrameView.h"
#import "AppearanceMetrics.h"
#import "VEMediaDrop.h"
#import "VESpectrumView.h"

enum { kVESpectrumBandCount = 16 };

static const CGFloat kHintWidth = 260.0;

@implementation VEViewerFrameView
{
  NSImage *_frameImage;
  VESpectrumView *_spectrumView;
  VESafeAreaMode _safeAreaMode;
  NSString *_hint;
  __unsafe_unretained id <VEViewerKeyTarget> _keyTarget;
  __unsafe_unretained id <VEViewerDropTarget> _dropTarget;
  BOOL _dropActive;
}

@synthesize keyTarget = _keyTarget;
@synthesize dropTarget = _dropTarget;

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
      [self registerForDraggedTypes: [VEMediaDrop pasteboardTypes]];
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

- (NSString *)hint
{
  return _hint;
}

- (void)setHint:(NSString *)hint
{
  if (_hint == hint || [_hint isEqualToString: hint])
    return;
  [_hint release];
  _hint = [hint copy];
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
  NSString *chars = [event charactersIgnoringModifiers];
  unichar key = [chars length] == 1 ? [chars characterAtIndex: 0] : 0;
  switch (key)
    {
      case NSLeftArrowFunctionKey:
        [_keyTarget stepBackward: self];
        return;
      case NSRightArrowFunctionKey:
        [_keyTarget stepForward: self];
        return;
      case ' ':
        [_keyTarget togglePlayPause: self];
        return;
      case 'j':
      case 'J':
        [_keyTarget shuttle: -1];
        return;
      case 'k':
      case 'K':
        [_keyTarget shuttle: 0];
        return;
      case 'l':
      case 'L':
        [_keyTarget shuttle: 1];
        return;
      default:
        [super keyDown: event];
        return;
    }
}

- (NSMenu *)menuForEvent:(NSEvent *)event
{
  (void)event;
  return [_keyTarget menuForPicture];
}

#pragma mark - Media dropped here

- (void)setDropActive:(BOOL)active
{
  if (_dropActive == active)
    return;
  _dropActive = active;
  [self setNeedsDisplay: YES];
}

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender
{
  BOOL takes = [[sender draggingPasteboard]
    availableTypeFromArray: [VEMediaDrop pasteboardTypes]] != nil;
  [self setDropActive: takes];
  return takes ? NSDragOperationCopy : NSDragOperationNone;
}

- (NSDragOperation)draggingUpdated:(id <NSDraggingInfo>)sender
{
  return [self draggingEntered: sender];
}

- (void)draggingExited:(id <NSDraggingInfo>)sender
{
  (void)sender;
  [self setDropActive: NO];
}

- (BOOL)performDragOperation:(id <NSDraggingInfo>)sender
{
  [self setDropActive: NO];
  VEMediaDrop *drop =
    [VEMediaDrop dropFromPasteboard: [sender draggingPasteboard]];
  if (drop == nil)
    return NO;
  [_dropTarget frameView: self didAcceptDrop: drop];
  return YES;
}

/* A frame in the yellow of the insertion mark, and in words what letting go
 * will do. */
- (void)drawDropMark
{
  NSRect bounds = [self bounds];
  [[NSColor colorWithCalibratedRed: 1.0 green: 0.85 blue: 0.2 alpha: 1.0] set];
  NSFrameRectWithWidth(bounds, 4.0);

  NSString *text = _(@"Add to Film");
  NSDictionary *attributes = @{
    NSFontAttributeName: [NSFont boldSystemFontOfSize: 14],
    NSForegroundColorAttributeName: [NSColor whiteColor]
  };
  NSSize size = [text sizeWithAttributes: attributes];
  NSRect box = NSMakeRect(floor(NSMidX(bounds) - size.width / 2.0) - 12.0,
                          floor(NSMaxY(bounds) - size.height) - 28.0,
                          size.width + 24.0, size.height + 12.0);
  [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.8] setFill];
  [[NSBezierPath bezierPathWithRoundedRect: box xRadius: 6 yRadius: 6] fill];
  [text drawAtPoint: NSMakePoint(NSMinX(box) + 12.0, NSMinY(box) + 6.0)
     withAttributes: attributes];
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
  [self drawPicture];
  if (_dropActive)
    [self drawDropMark];
  else if (_hint != nil)
    [self drawHint];
}

- (void)drawHint
{
  NSMutableParagraphStyle *centered =
    [[[NSParagraphStyle defaultParagraphStyle] mutableCopy] autorelease];
  [centered setAlignment: NSCenterTextAlignment];
  NSDictionary *attributes = @{
    NSFontAttributeName: METRICS_FONT_SYSTEM_REGULAR_13,
    NSForegroundColorAttributeName:
      [NSColor colorWithCalibratedWhite: 0.65 alpha: 1.0],
    NSParagraphStyleAttributeName: centered
  };
  /* Two lines are enough at this width, in German too. */
  NSRect bounds = [self bounds];
  CGFloat width = MIN(kHintWidth, NSWidth(bounds) - 2.0 * METRICS_SPACE_8);
  CGFloat height = 3.0 * [_hint sizeWithAttributes: attributes].height;
  [_hint drawInRect: NSMakeRect(floor(NSMidX(bounds) - width / 2.0),
                                floor(NSMidY(bounds) - height / 2.0),
                                width, height)
     withAttributes: attributes];
}

- (void)drawPicture
{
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
  [self unregisterDraggedTypes];
  [_frameImage release];
  [_hint release];
  [super dealloc];
}

@end
