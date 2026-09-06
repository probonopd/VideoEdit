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
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self)
    {
      _spectrumView = [[VESpectrumView alloc] initWithBandCount: kVESpectrumBandCount];
      [_spectrumView setAutoresizingMask: NSViewWidthSizable];
      [self addSubview: _spectrumView];
      [_spectrumView release];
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

  CGFloat spectrumHeight = 0.0;
  if (bounds.size.height > 120.0)
    spectrumHeight = (bounds.size.height > 300.0) ? 56.0 : 48.0;

  NSRect videoRect = NSMakeRect(0.0, spectrumHeight, bounds.size.width, bounds.size.height - spectrumHeight);
  if (videoRect.size.height < 40.0)
    videoRect = bounds;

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
}

- (void)dealloc
{
  [_frameImage release];
  [super dealloc];
}

@end
