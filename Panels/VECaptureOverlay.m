/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECaptureOverlay.h"
#import "VELook.h"
#import "VEDialogLayout.h"
#import "VELevelMeterView.h"
#import "VEXConnection.h"
#import "AppearanceMetrics.h"

#import <GNUstepGUI/GSDisplayServer.h>
#include <X11/Xlib.h>

/* Room for the outline between the picture and what stands beside it. */
static const double kDistance = 8.0;

/* A window that is seen and clicked, but never the one that is typed into:
 * that stays the one that is being shown. */
@interface VEOverlayPanel : NSPanel
@end

@implementation VEOverlayPanel

- (BOOL)canBecomeKeyWindow
{
  return NO;
}

- (BOOL)canBecomeMainWindow
{
  return NO;
}

@end

/* A button that works with the first click. */
@interface VEOverlayButton : NSButton
@end

@implementation VEOverlayButton

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  (void)event;
  return YES;
}

@end

static NSPanel *NewPanel(NSSize size)
{
  NSPanel *panel = [[VEOverlayPanel alloc]
    initWithContentRect: NSMakeRect(0, 0, size.width, size.height)
              styleMask: NSBorderlessWindowMask
                         | NSNonactivatingPanelMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  [panel setLevel: NSStatusWindowLevel];
  [panel setHidesOnDeactivate: NO];
  [panel setCanHide: NO];
  [panel setReleasedWhenClosed: NO];
  return panel;
}

static Window XWindowOf(NSWindow *window)
{
  void *device =
    [GSServerForWindow(window) windowDevice: [window windowNumber]];
  return (Window)(uintptr_t)device;
}

/* How large the window is in pixels, whatever the scale of the interface
 * makes of its size in points. */
static NSSize PixelSize(NSWindow *window, VEXConnection *x)
{
  int left, top;
  unsigned int width = 0, height = 0, border, depth;
  Window root;
  [x beginCatchingErrors];
  XGetGeometry([x display], XWindowOf(window), &root, &left, &top, &width,
               &height, &border, &depth);
  if ([x endCatchingErrors] != 0)
    return [window frame].size;
  return NSMakeSize(width, height);
}

/* The window shall be at a pixel of the screen. Asking the X server for it
 * needs no knowledge of the toolkit's scale, and the toolkit learns of the
 * new place as if the user had moved the window. */
static void MoveTo(NSWindow *window, NSPoint pixel, VEXConnection *x)
{
  [x beginCatchingErrors];
  XMoveWindow([x display], XWindowOf(window), (int)pixel.x, (int)pixel.y);
  XRaiseWindow([x display], XWindowOf(window));
  [x endCatchingErrors];
}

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

@interface VECaptureMessageView : NSView
@property (nonatomic, copy) NSString *big;
@property (nonatomic, copy) NSString *text;
- (NSSize)neededSize;
@end

@implementation VECaptureMessageView

@synthesize big = _big;
@synthesize text = _text;

- (void)dealloc
{
  [_big release];
  [_text release];
  [super dealloc];
}

- (NSDictionary *)attributesOfSize:(CGFloat)size
{
  return @{ NSFontAttributeName: size > 40.0
              ? [NSFont boldSystemFontOfSize: size]
              : [NSFont systemFontOfSize: size],
            NSForegroundColorAttributeName: [NSColor whiteColor] };
}

- (NSSize)neededSize
{
  NSSize text = [_text sizeWithAttributes: [self attributesOfSize: 15.0]];
  NSSize big = _big == nil ? NSZeroSize
    : [_big sizeWithAttributes: [self attributesOfSize: 84.0]];
  return NSMakeSize(ceil(MAX(text.width, big.width)) + 2 * METRICS_SPACE_24,
                    ceil(text.height + big.height) + 2 * METRICS_SPACE_16);
}

- (BOOL)isOpaque
{
  return YES;
}

- (void)drawRect:(NSRect)dirty
{
  (void)dirty;
  NSRect bounds = [self bounds];
  [[NSColor colorWithCalibratedWhite: 0.12 alpha: 1.0] set];
  NSRectFill(bounds);
  NSDictionary *small = [self attributesOfSize: 15.0];
  NSSize size = [_text sizeWithAttributes: small];
  [_text drawAtPoint: NSMakePoint((NSWidth(bounds) - size.width) / 2.0,
                                  METRICS_SPACE_16)
      withAttributes: small];
  if (_big == nil)
    return;
  NSDictionary *large = [self attributesOfSize: 84.0];
  NSSize number = [_big sizeWithAttributes: large];
  [_big drawAtPoint: NSMakePoint((NSWidth(bounds) - number.width) / 2.0,
                                 METRICS_SPACE_16 + size.height)
     withAttributes: large];
}

@end

@implementation VECaptureMessage
{
  NSPanel *_panel;
  VECaptureMessageView *_view;
  VEXConnection *_connection;
}

- (void)dealloc
{
  [_panel orderOut: nil];
  [_panel release];
  [_view release];
  [_connection release];
  [super dealloc];
}

- (void)showBig:(NSString *)big
           text:(NSString *)text
         within:(NSRect)frame
          atTop:(BOOL)atTop
{
  if (_view == nil)
    {
      _view = [[VECaptureMessageView alloc] initWithFrame: NSZeroRect];
      _connection = [[VEXConnection connection] retain];
    }
  BOOL isNew = _panel == nil
    || (_view.big == nil) != (big == nil) || ![_view.text isEqual: text];
  _view.big = big;
  _view.text = text;
  if (isNew)
    {
      NSSize size = [_view neededSize];
      if (big != nil)
        size.width = MAX(size.width, 160.0);
      [_panel orderOut: nil];
      [_panel release];
      _panel = NewPanel(size);
      [_view setFrame: NSMakeRect(0, 0, size.width, size.height)];
      [_panel setContentView: _view];
      [_panel orderFrontRegardless];
      NSSize pixels = PixelSize(_panel, _connection);
      MoveTo(_panel,
             NSMakePoint(NSMidX(frame) - pixels.width / 2.0,
                         atTop ? NSMinY(frame) + 60.0
                               : NSMidY(frame) - pixels.height / 2.0),
             _connection);
    }
  [_view setNeedsDisplay: YES];
  [_panel displayIfNeeded];
}

/* Returns when the server has taken it off the screen. */
- (void)hide
{
  if (_panel == nil)
    return;
  Window window = XWindowOf(_panel);
  [_panel orderOut: nil];
  XSync([GSCurrentServer() serverDevice], False);
  for (int i = 0; i < 100 && [_connection isWindowVisible: window]; i++)
    [NSThread sleepForTimeInterval: 0.01];
  [_panel release];
  _panel = nil;
}

- (BOOL)isVisible
{
  return _panel != nil;
}

@end

@implementation VECaptureControl
{
  NSPanel *_panel;
  NSTextField *_time;
  VELevelMeterView *_meter;
  NSButton *_pause;
  VEXConnection *_connection;
}

- (NSButton *)buttonWithTitle:(NSString *)title
                      toolTip:(NSString *)toolTip
                       target:(id)target
                       action:(SEL)action
{
  /* As wide as the longer of the two titles it can have. */
  CGFloat width = 0.0;
  for (NSString *text in @[ title, _(@"Resume") ])
    width = MAX(width, NSWidth([[VEDialogLayout
      pushButtonWithTitle: text target: nil action: NULL] frame]));
  VEOverlayButton *button = [[[VEOverlayButton alloc] initWithFrame:
    NSMakeRect(0, 0, width, METRICS_BUTTON_HEIGHT)] autorelease];
  [button setButtonType: NSMomentaryPushInButton];
  [button setBezelStyle: [VELook pushButtonBezelStyle]];
  [button setTitle: title];
  [button setTarget: target];
  [button setAction: action];
  [button setToolTip: toolTip];
  return button;
}

- (instancetype)initWithTarget:(id)target
                   pauseAction:(SEL)pauseAction
                    stopAction:(SEL)stopAction
{
  self = [super init];
  if (self != nil)
    {
      _connection = [[VEXConnection connection] retain];
      _time = [[VEDialogLayout valueLabelWithString: @"00:00:00" width: 74]
                retain];
      _meter = [[VELevelMeterView alloc] initWithFrame:
                 NSMakeRect(0, 0, 80, 10)];
      _pause = [[self buttonWithTitle: _(@"Pause")
                              toolTip: _(@"Interrupt the recording. What "
                                         @"happens until you resume is not "
                                         @"in the film.")
                               target: target action: pauseAction] retain];
      NSButton *stop =
        [self buttonWithTitle: _(@"Stop")
                      toolTip: _(@"End the recording and put it into the "
                                 @"film")
                       target: target action: stopAction];
      CGFloat x = METRICS_SPACE_12;
      const CGFloat height = 40.0;
      NSArray<NSView *> *views = @[ _time, _meter, _pause, stop ];
      _panel = NewPanel(NSMakeSize(10, height));
      NSView *content = [[[NSView alloc] initWithFrame:
        NSMakeRect(0, 0, 10, height)] autorelease];
      for (NSView *view in views)
        {
          [content addSubview: view];
          [view setFrameOrigin: NSMakePoint(x,
            floor((height - NSHeight([view frame])) / 2.0))];
          x += NSWidth([view frame]) + METRICS_SPACE_12;
        }
      [_panel setContentSize: NSMakeSize(x, height)];
      [content setFrame: NSMakeRect(0, 0, x, height)];
      [_panel setContentView: content];
    }
  return self;
}

- (void)dealloc
{
  [_panel orderOut: nil];
  [_panel release];
  [_time release];
  [_meter release];
  [_pause release];
  [_connection release];
  [super dealloc];
}

+ (NSRect)placeForSize:(NSSize)size
                beside:(NSRect)frame
              monitors:(NSArray<NSValue *> *)monitors
{
  double w = size.width, h = size.height;
  double x = NSMidX(frame) - w / 2.0, y = NSMidY(frame) - h / 2.0;
  const NSPoint places[] = {
    { x, NSMaxY(frame) + kDistance }, { x, NSMinY(frame) - kDistance - h },
    { NSMaxX(frame) + kDistance, y }, { NSMinX(frame) - kDistance - w, y }
  };
  for (NSValue *monitor in monitors)
    {
      NSRect screen = [monitor rectValue];
      for (int i = 0; i < 4; i++)
        {
          NSRect place = { places[i], size };
          /* Along the edge it can move until it is on the monitor. */
          if (i < 2)
            place.origin.x = MAX(NSMinX(screen),
                                 MIN(place.origin.x, NSMaxX(screen) - w));
          else
            place.origin.y = MAX(NSMinY(screen),
                                 MIN(place.origin.y, NSMaxY(screen) - h));
          if (NSContainsRect(screen, place)
              && !NSIntersectsRect(place, frame))
            return place;
        }
    }
  /* A monitor that is not recorded has room somewhere. */
  for (NSValue *monitor in monitors)
    {
      NSRect screen = [monitor rectValue];
      NSRect place = { { NSMidX(screen) - w / 2.0,
                         NSMaxY(screen) - h - 60.0 }, size };
      if (!NSIntersectsRect(screen, frame))
        return place;
    }
  return NSZeroRect;
}

- (BOOL)showBeside:(NSRect)frame
{
  NSMutableArray *monitors = [NSMutableArray array];
  for (NSDictionary *monitor in [_connection monitors])
    [monitors addObject: monitor[@"frame"]];
  NSRect place =
    [VECaptureControl placeForSize: PixelSize(_panel, _connection)
                            beside: frame monitors: monitors];
  if (NSIsEmptyRect(place))
    {
      [self hide];
      return NO;
    }
  if (![_panel isVisible])
    [_panel orderFrontRegardless];
  MoveTo(_panel, place.origin, _connection);
  return YES;
}

- (void)showTime:(NSString *)time level:(double)level paused:(BOOL)paused
{
  [_time setStringValue: time];
  NSString *title = paused ? _(@"Resume") : _(@"Pause");
  if (![[_pause title] isEqualToString: title])
    [_pause setTitle: title];
  [_meter showLevel: level];
}

- (void)hide
{
  [_panel orderOut: nil];
}

- (NSWindow *)window
{
  return _panel;
}

@end
