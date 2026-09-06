/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEViewerFrameView.h"

@implementation VEViewerFrameView
{
  NSImage *_frameImage;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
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

- (BOOL)isOpaque
{
  /* Black background always painted; lets the window server skip
   * unnecessary compositing behind us. */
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

  /* Aspect-fit so the whole frame stays visible with black bars filling
   * the rest - never stretch or crop the preview. */
  CGFloat scale = MIN(bounds.size.width / imageSize.width,
                      bounds.size.height / imageSize.height);
  NSSize drawSize = NSMakeSize(imageSize.width * scale, imageSize.height * scale);
  NSRect frameRect = NSMakeRect((bounds.size.width - drawSize.width) / 2.0,
                                (bounds.size.height - drawSize.height) / 2.0,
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
