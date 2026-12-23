/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECaptureOverlay.h"
#import "VECaptureWindows.h"
#import "VEXConnection.h"
#import "AppearanceMetrics.h"

#import <GNUstepGUI/GSDisplayServer.h>
#include <X11/Xlib.h>

@implementation VEHiddenWindows
{
  NSArray<NSWindow *> *_windows;
  NSWindow *_keyWindow;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _keyWindow = [[NSApp keyWindow] retain];
      NSMutableArray<NSWindow *> *windows = [NSMutableArray array];
      for (NSWindow *window in [NSApp orderedWindows])
        if ([window isVisible])
          [windows addObject: window];
      /* The ordered windows are without the panels, which stand in front. */
      for (NSWindow *window in [NSApp windows])
        if ([window isKindOfClass: [NSPanel class]] && [window isVisible]
            && ([window styleMask] & NSTitledWindowMask) != 0)
          [windows insertObject: window atIndex: 0];
      _windows = [windows copy];
      /* The application in front gets the keyboard and shows its menu. */
      [NSApp deactivate];
      for (NSWindow *window in _windows)
        [window orderOut: nil];
    }
  return self;
}

- (void)dealloc
{
  [_windows release];
  [_keyWindow release];
  [super dealloc];
}

- (void)show
{
  for (NSWindow *window in [_windows reverseObjectEnumerator])
    [window orderFrontRegardless];
  [NSApp activateIgnoringOtherApps: YES];
  [_keyWindow makeKeyAndOrderFront: nil];
}

@end

static const CGFloat kTextSize = 18.0;

@interface VECaptureMessageView : NSView
@property (nonatomic, copy) NSString *text;
- (NSSize)neededSize;
@end

@implementation VECaptureMessageView

@synthesize text = _text;

- (void)dealloc
{
  [_text release];
  [super dealloc];
}

- (NSDictionary *)attributes
{
  return @{ NSFontAttributeName: [NSFont systemFontOfSize: kTextSize],
            NSForegroundColorAttributeName: [NSColor whiteColor] };
}

- (NSSize)neededSize
{
  NSSize text = [_text sizeWithAttributes: [self attributes]];
  return NSMakeSize(ceil(text.width) + 2 * METRICS_SPACE_24,
                    ceil(text.height) + 2 * METRICS_SPACE_16);
}

- (BOOL)isOpaque
{
  return YES;
}

- (void)drawRect:(NSRect)dirty
{
  (void)dirty;
  [[NSColor colorWithCalibratedWhite: 0.12 alpha: 1.0] set];
  NSRectFill([self bounds]);
  [_text drawAtPoint: NSMakePoint(METRICS_SPACE_24, METRICS_SPACE_16)
      withAttributes: [self attributes]];
}

@end

@implementation VECaptureMessage
{
  NSPanel *_panel;
  VEXConnection *_connection;
}

- (void)dealloc
{
  [_panel orderOut: nil];
  [_panel release];
  [_connection release];
  [super dealloc];
}

- (void)showText:(NSString *)text within:(NSRect)frame
{
  if (_connection == nil)
    _connection = [[VEXConnection connection] retain];
  [_panel orderOut: nil];
  [_panel release];
  VECaptureMessageView *view =
    [[[VECaptureMessageView alloc] initWithFrame: NSZeroRect] autorelease];
  view.text = text;
  _panel = VENewCapturePanel([view neededSize]);
  [_panel setContentView: view];
  [_panel orderFrontRegardless];
  NSSize pixels = VEPixelSizeOfWindow(_panel, _connection);
  VEMoveWindow(_panel, NSMakePoint(NSMidX(frame) - pixels.width / 2.0,
                                   NSMinY(frame) + 60.0), _connection);
  [_panel displayIfNeeded];
}

/* Returns when the server has taken it off the screen. */
- (void)hide
{
  if (_panel == nil)
    return;
  VEHideWindow(_panel, _connection);
  [_panel release];
  _panel = nil;
}

@end
