/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMediaLibraryPane.h"
#import "VEMediaBrowserView.h"

/* A turn of the wheel moves about half a row of pictures. */
static const CGFloat kLineScroll = 22.0;

@implementation VEMediaLibraryPane
{
  VEMediaBrowserView *_browser;
}

@synthesize scrollView = _scrollView;

- (instancetype)initWithBrowser:(VEMediaBrowserView *)browser
                          frame:(NSRect)frame
{
  self = [super initWithFrame: frame];
  if (self != nil)
    {
      _browser = [browser retain];
      _scrollView = [[NSScrollView alloc] initWithFrame: [self bounds]];
      [_scrollView setHasVerticalScroller: YES];
      [_scrollView setAutohidesScrollers: YES];
      [_scrollView setBorderType: NSNoBorder];
      [_scrollView setBackgroundColor: [VEMediaBrowserView groundColor]];
      [_scrollView setVerticalLineScroll: kLineScroll];
      [_browser setFrameSize: [_scrollView contentSize]];
      [_browser setAutoresizingMask: NSViewWidthSizable];
      [_scrollView setDocumentView: _browser];
      [self addSubview: _scrollView];
      [self addSubview: [_browser barView]];
      [[NSNotificationCenter defaultCenter]
        addObserver: self
           selector: @selector(layoutPane)
               name: VEMediaBrowserBarDidChangeNotification
             object: _browser];
      [self layoutPane];
    }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_scrollView release];
  [_browser release];
  [super dealloc];
}

- (BOOL)isFlipped
{
  return YES;
}

- (void)layoutPane
{
  NSView *bar = [_browser barView];
  NSSize size = [self bounds].size;
  [_browser layoutBarForWidth: size.width];
  [bar setFrameOrigin: NSZeroPoint];
  CGFloat top = NSHeight([bar frame]);
  [_scrollView setFrame: NSMakeRect(0, top, size.width,
                                    MAX(0.0, size.height - top))];
  [_browser resizeToContent];
  [self setNeedsDisplay: YES];
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
  (void)oldSize;
  [self layoutPane];
}

@end
