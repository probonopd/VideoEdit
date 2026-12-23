/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECaptureControl.h"
#import "VECaptureButton.h"
#import "VECaptureWindows.h"
#import "VEDialogLayout.h"
#import "VELevelMeterView.h"
#import "VEScreenPixels.h"
#import "VEXConnection.h"
#import "AppearanceMetrics.h"

#include <math.h>

/* Room for the outline between the picture and what stands beside it. */
static const double kDistance = 8.0;
/* From the status items, which become wider and narrower. */
static const double kDistanceInBar = 24.0;
static const CGFloat kPanelHeight = 40.0;
static const CGFloat kStopHeight = 24.0;
static const NSSize kPlateSize = { 460.0, 250.0 };
static const double kFlightSeconds = 0.4;

/* The menu bar goes on behind the buttons that stand in it. */
@interface VEBarView : NSView
@property (nonatomic, retain) VEScreenPixels *pixels;
@end

@implementation VEBarView

@synthesize pixels = _pixels;

- (void)dealloc
{
  [_pixels release];
  [super dealloc];
}

- (BOOL)isOpaque
{
  return YES;
}

/* Every column of it looks the same. Each row is painted down to the bottom,
 * which leaves no seams at a fractional scale. */
- (void)drawRect:(NSRect)dirty
{
  (void)dirty;
  NSRect rest = [self bounds];
  CGFloat step = NSHeight(rest) / MAX(1, _pixels.height);
  for (int row = 0; row < _pixels.height; row++)
    {
      int red, green, blue;
      [_pixels getRed: &red green: &green blue: &blue ofRow: row];
      [[NSColor colorWithDeviceRed: red / 255.0 green: green / 255.0
                              blue: blue / 255.0 alpha: 1.0] set];
      NSRectFill(rest);
      rest.size.height -= step;
    }
}

@end

@implementation VECaptureControl
{
  id _target;
  SEL _pauseAction;
  SEL _stopAction;
  NSPanel *_panel;
  VECaptureButton *_stop;
  NSButton *_pause;
  /* Nil in the menu bar, where there is no room for it. */
  VELevelMeterView *_meter;
  VEXConnection *_connection;
  VEControlPlace _place;
  NSRect _frame;
  VEScreenPixels *_cover;
  NSPoint _coverOrigin;
  BOOL _inBar;
}

@synthesize place = _place;
@synthesize frame = _frame;
@synthesize cover = _cover;
@synthesize coverOrigin = _coverOrigin;

- (instancetype)initWithTarget:(id)target
                   pauseAction:(SEL)pauseAction
                    stopAction:(SEL)stopAction
{
  self = [super init];
  if (self != nil)
    {
      _target = target;
      _pauseAction = pauseAction;
      _stopAction = stopAction;
      _connection = [[VEXConnection connection] retain];
      [self buildPanel];
    }
  return self;
}

- (void)dealloc
{
  [_panel orderOut: nil];
  [_panel release];
  [_cover release];
  [_connection release];
  [super dealloc];
}

#pragma mark - Building

- (NSButton *)pushButton
{
  /* As wide as the longer of the two titles it can have. */
  CGFloat width = 0.0;
  for (NSString *text in @[ _(@"Pause"), _(@"Resume") ])
    width = MAX(width, NSWidth([[VEDialogLayout
      pushButtonWithTitle: text target: nil action: NULL] frame]));
  NSButton *button = [VEDialogLayout pushButtonWithTitle: _(@"Pause")
                                                  target: _target
                                                  action: _pauseAction];
  [button setFrame: NSMakeRect(0, 0, width, METRICS_BUTTON_HEIGHT)];
  return button;
}

- (void)setContent:(NSView *)content ofViews:(NSArray<NSView *> *)views
              side:(CGFloat)side gap:(CGFloat)gap height:(CGFloat)height
{
  CGFloat x = side;
  for (NSView *view in views)
    {
      [content addSubview: view];
      [view setFrameOrigin: NSMakePoint(x,
        floor((height - NSHeight([view frame])) / 2.0))];
      x += NSWidth([view frame]) + (view == [views lastObject] ? side : gap);
    }
  [_panel orderOut: nil];
  [_panel release];
  _panel = VENewCapturePanel(NSMakeSize(x, height));
  [content setFrame: NSMakeRect(0, 0, x, height)];
  [_panel setContentView: content];
}

- (void)makeStopOfHeight:(CGFloat)height
{
  _stop = [VECaptureButton stopButtonWithTarget: _target action: _stopAction];
  _stop.time = @"00:00:00";
  [_stop setFrame: NSMakeRect(0, 0, [_stop widthForHeight: height], height)];
}

/* A window of its own, beside the picture or in the corner. */
- (void)buildPanel
{
  [self makeStopOfHeight: kStopHeight];
  _meter = [[[VELevelMeterView alloc] initWithFrame:
              NSMakeRect(0, 0, 80, 10)] autorelease];
  _pause = [self pushButton];
  [_stop setToolTip:
    _(@"End the recording and put it into the film")];
  [_pause setToolTip: _(@"Interrupt the recording. What happens until you "
                        @"resume is not in the film.")];
  [self setContent: [[[NSView alloc] initWithFrame: NSZeroRect] autorelease]
           ofViews: @[ _stop, _meter, _pause ]
              side: METRICS_SPACE_12 gap: METRICS_SPACE_12
            height: kPanelHeight];
  _inBar = NO;
}

/* As high as the menu bar. Without tooltips: they would be in the film. */
- (void)buildInBar:(VEScreenPixels *)bar scale:(double)scale
{
  int red, green, blue;
  [bar getRed: &red green: &green blue: &blue ofRow: bar.height / 2];
  BOOL isDark = red + green + blue < 3 * 110;
  CGFloat height = bar.height / 2 * 2 / scale;
  [self makeStopOfHeight: floor(height - 2.0)];
  CGFloat small = floor(height - 6.0);
  VECaptureButton *pause =
    [VECaptureButton plainButtonWithTitle: _(@"Pause") target: _target
                                   action: _pauseAction];
  pause.ink = isDark ? [NSColor whiteColor] : [NSColor blackColor];
  [pause setFrame: NSMakeRect(0, 0, [pause widthForHeight: small], small)];
  _pause = pause;
  _meter = nil;
  VEBarView *content =
    [[[VEBarView alloc] initWithFrame: NSZeroRect] autorelease];
  content.pixels = bar;
  [self setContent: content ofViews: @[ _stop, _pause ]
              side: 4.0 gap: METRICS_SPACE_8 height: height];
  _inBar = YES;
}

#pragma mark - The place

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

- (NSArray<NSValue *> *)monitors
{
  NSMutableArray *monitors = [NSMutableArray array];
  for (NSDictionary *monitor in [_connection monitors])
    [monitors addObject: monitor[@"frame"]];
  return monitors;
}

/* Remembers what is there now, as far as it is in the picture. Even numbers
 * from the edge of the picture: a color of the film is as large as four of
 * its pixels. */
- (void)takeCoverFrom:(NSRect)frame
{
  NSRect part = NSIntersectionRect(_frame, frame);
  if (NSIsEmptyRect(part))
    return;
  double right = ceil((NSMaxX(part) - NSMinX(frame)) / 2.0) * 2.0;
  double bottom = ceil((NSMaxY(part) - NSMinY(frame)) / 2.0) * 2.0;
  _coverOrigin = NSMakePoint(
    floor((NSMinX(part) - NSMinX(frame)) / 2.0) * 2.0,
    floor((NSMinY(part) - NSMinY(frame)) / 2.0) * 2.0);
  _cover = [[_connection pixelsIn:
    NSMakeRect(NSMinX(frame) + _coverOrigin.x, NSMinY(frame) + _coverOrigin.y,
               MIN(right, NSWidth(frame)) - _coverOrigin.x,
               MIN(bottom, NSHeight(frame)) - _coverOrigin.y)] retain];
}

- (BOOL)chooseInBarOf:(NSRect)monitor forFrame:(NSRect)frame
                scale:(double)scale
{
  NSRect bar = [_connection menuBarIn: monitor];
  VEScreenPixels *pixels = NSIsEmptyRect(bar)
    ? nil : [_connection pixelsIn: bar];
  if (pixels == nil)
    return NO;
  [self buildInBar: pixels scale: scale];
  NSSize size = VEPixelSizeOfWindow(_panel, _connection);
  NSInteger x = [pixels freePlaceOfWidth: (int)size.width
                                distance: (int)(kDistanceInBar * scale)];
  if (x == NSNotFound)
    return NO;
  /* On the grid of the film's colors. */
  double left = NSMinX(bar) + x;
  left -= fmod(left - NSMinX(frame), 2.0);
  _frame = (NSRect){ { left, NSMinY(bar) }, size };
  /* What lies behind it is what is painted behind the buttons. */
  VEScreenPixels *behind = [_connection pixelsIn: _frame];
  if (behind == nil)
    return NO;
  ((VEBarView *)[_panel contentView]).pixels = behind;
  _place = VEControlPlaceMenuBar;
  [self takeCoverFrom: frame];
  return YES;
}

- (VEControlPlace)chooseForFrame:(NSRect)frame
{
  [_cover release];
  _cover = nil;
  if (_inBar)
    [self buildPanel];
  NSSize size = VEPixelSizeOfWindow(_panel, _connection);
  double scale = size.width / NSWidth([_panel frame]);
  NSArray<NSValue *> *monitors = [self monitors];
  _frame = [VECaptureControl placeForSize: size beside: frame
                                 monitors: monitors];
  if (!NSIsEmptyRect(_frame))
    return _place = VEControlPlaceBeside;
  NSRect recorded = NSZeroRect;
  for (NSValue *monitor in monitors)
    if (NSIntersectsRect([monitor rectValue], frame))
      {
        if (NSIsEmptyRect(recorded))
          recorded = [monitor rectValue];
        if ([self chooseInBarOf: [monitor rectValue] forFrame: frame
                          scale: scale])
          return _place;
      }
  if (_inBar)
    [self buildPanel];
  NSRect bar = [_connection menuBarIn: recorded];
  _frame.size = size;
  _frame.origin = NSMakePoint(NSMaxX(recorded) - size.width - kDistance,
    MAX(NSMinY(recorded), NSMaxY(bar)) + kDistance);
  return _place = VEControlPlaceCorner;
}

- (NSRect)stopFrame
{
  double scale = NSWidth(_frame) / NSWidth([_panel frame]);
  NSRect button = [_stop frame];
  return NSMakeRect(
    NSMinX(_frame) + NSMinX(button) * scale,
    NSMinY(_frame) + (NSHeight([_panel frame]) - NSMaxY(button)) * scale,
    NSWidth(button) * scale, NSHeight(button) * scale);
}

#pragma mark - Showing

- (void)show
{
  if ([_panel isVisible])
    VEMoveWindow(_panel, _frame.origin, _connection);
  else
    VEShowWindow(_panel, _frame.origin, _connection);
}

- (void)followFrame:(NSRect)frame
{
  /* In the menu bar it is in nobody's way. */
  if (_place == VEControlPlaceMenuBar)
    return;
  NSString *time = [[_stop.time copy] autorelease];
  [self chooseForFrame: frame];
  _stop.time = time;
  [self show];
}

- (void)raise
{
  if ([_panel isVisible])
    VEMoveWindow(_panel, _frame.origin, _connection);
}

- (void)showTime:(NSString *)time level:(double)level paused:(BOOL)paused
{
  _stop.time = time;
  _stop.paused = paused;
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

@implementation VECountdownPlate
{
  id _target;
  SEL _action;
  NSPanel *_panel;
  VECaptureButton *_button;
  VEXConnection *_connection;
  NSRect _frame;
}

- (instancetype)initWithTarget:(id)target action:(SEL)action
{
  self = [super init];
  if (self != nil)
    {
      _target = target;
      _action = action;
      _connection = [[VEXConnection connection] retain];
    }
  return self;
}

- (void)dealloc
{
  [_panel orderOut: nil];
  [_panel release];
  [_connection release];
  [super dealloc];
}

/* Its size in pixels, for a flight that ends in a place of the screen. */
- (void)setFrame:(NSRect)frame scale:(double)scale
{
  double height = NSHeight([_connection screenFrame]);
  [_panel setFrame: NSMakeRect(NSMinX(frame) / scale,
                               (height - NSMaxY(frame)) / scale,
                               NSWidth(frame) / scale,
                               NSHeight(frame) / scale)
           display: YES];
  VERoundWindow(_panel, [VECaptureButton radiusForHeight: NSHeight(frame)],
                _connection);
}

- (void)showNumber:(int)number shortcut:(NSString *)shortcut
            within:(NSRect)frame
{
  if (_panel == nil)
    {
      _panel = VENewCapturePanel(kPlateSize);
      _button = [VECaptureButton stopButtonWithTarget: _target
                                               action: _action];
      [_button setTitle: _(@"Stop")];
      [_button setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
      _button.shortcut = shortcut;
      [_panel setContentView: _button];
      /* No larger than a small area has room for. */
      NSSize size = VEPixelSizeOfWindow(_panel, _connection);
      double part = MIN(1.0, MIN(NSWidth(frame) * 0.9 / size.width,
                                 NSHeight(frame) * 0.9 / size.height));
      if (part < 1.0)
        [_panel setContentSize: NSMakeSize(kPlateSize.width * part,
                                           kPlateSize.height * part)];
      size = VEPixelSizeOfWindow(_panel, _connection);
      _frame = NSMakeRect(floor(NSMidX(frame) - size.width / 2.0),
                          floor(NSMidY(frame) - size.height / 2.0),
                          size.width, size.height);
    }
  _button.number = [NSString stringWithFormat: @"%d", number];
  if (![_panel isVisible])
    {
      VERoundWindow(_panel, [VECaptureButton radiusForHeight:
                               NSHeight(_frame)], _connection);
      VEShowWindow(_panel, _frame.origin, _connection);
    }
  [_panel displayIfNeeded];
}

+ (double)secondsOfFlight
{
  return kFlightSeconds;
}

- (void)flyTo:(NSRect)place within:(double)seconds
{
  double flight = MIN(seconds, kFlightSeconds);
  if (_panel != nil && flight > 0.0
      && ![[NSUserDefaults standardUserDefaults] boolForKey: @"GSReduceMotion"])
    {
      double scale = NSWidth(_frame) / NSWidth([_panel frame]);
      NSDate *began = [NSDate date];
      _button.number = nil;
      for (double part = 0.0; part < 1.0;)
        {
          part = MIN(1.0, -[began timeIntervalSinceNow] / flight);
          /* Slow, fast, slow. */
          double way = part * part * (3.0 - 2.0 * part);
          [self setFrame: NSMakeRect(
            NSMinX(_frame) + (NSMinX(place) - NSMinX(_frame)) * way,
            NSMinY(_frame) + (NSMinY(place) - NSMinY(_frame)) * way,
            NSWidth(_frame) + (NSWidth(place) - NSWidth(_frame)) * way,
            NSHeight(_frame) + (NSHeight(place) - NSHeight(_frame)) * way)
                   scale: scale];
          [NSThread sleepForTimeInterval: 0.015];
        }
    }
}

- (void)hide
{
  if (_panel == nil)
    return;
  VEHideWindow(_panel, _connection);
  [_panel release];
  _panel = nil;
  _button = nil;
}

- (BOOL)isVisible
{
  return _panel != nil;
}

@end
