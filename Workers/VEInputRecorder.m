/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEInputRecorder.h"
#import "VEKeyboardMap.h"
#import "VEXConnection.h"
#import "VEXWatcher.h"

#include <stdio.h>
#include <string.h>
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <X11/extensions/XInput2.h>

@interface VEInputRecorder () <VEXWatcherDelegate>
@end

@implementation VEInputRecorder
{
  VEXConnection *_connection;
  VEKeyboardMap *_map;
  VEXWatcher *_watcher;
  FILE *_file;
  NSSize _size;
  int _extension;
  BOOL _down[256];
  /* Seconds since 1970 at which the server's clock was at 0. */
  double _serverStart;
}

@synthesize origin = _origin;
@synthesize ignoredShortcuts = _ignoredShortcuts;
@synthesize ignoredFrame = _ignoredFrame;

/* The X server stamps every event with a clock of its own, which is right
 * even when the event is looked at later. A property that is changed brings
 * its present time. */
- (double)startOfServerClock
{
  Display *display = [_connection display];
  Window window = XCreateSimpleWindow(display, [_connection root], -10, -10,
                                      1, 1, 0, 0, 0);
  XSelectInput(display, window, PropertyChangeMask);
  XSync(display, False);
  double before = [[NSDate date] timeIntervalSince1970];
  XChangeProperty(display, window, XA_WM_NAME, XA_STRING, 8,
                  PropModeReplace, (const unsigned char *)"t", 1);
  XEvent event;
  XWindowEvent(display, window, PropertyChangeMask, &event);
  double after = [[NSDate date] timeIntervalSince1970];
  XDestroyWindow(display, window);
  return (before + after) / 2.0 - event.xproperty.time / 1000.0;
}

- (BOOL)listen
{
  Display *display = [_connection display];
  int event, error, major = 2, minor = 1;
  if (!XQueryExtension(display, "XInputExtension", &_extension, &event,
                       &error)
      || XIQueryVersion(display, &major, &minor) != Success)
    return NO;
  unsigned char bits[XIMaskLen(XI_LASTEVENT)];
  memset(bits, 0, sizeof(bits));
  XISetMask(bits, XI_RawKeyPress);
  XISetMask(bits, XI_RawKeyRelease);
  XISetMask(bits, XI_RawButtonPress);
  XIEventMask mask = { XIAllMasterDevices, sizeof(bits), bits };
  return XISelectEvents(display, [_connection root], &mask, 1) == Success;
}

- (instancetype)initWithFile:(NSString *)path frame:(NSRect)frame
{
  self = [super init];
  if (self != nil)
    {
      _connection = [[VEXConnection connection] retain];
      _origin = frame.origin;
      _size = frame.size;
      if (_connection != nil)
        _file = fopen([path fileSystemRepresentation], "a");
      if (_file == NULL || ![self listen])
        {
          [self release];
          return nil;
        }
      fprintf(_file, "%s\n",
              [[VEInputEvents headerForPictureSize: _size] UTF8String]);
      fflush(_file);
      _map = [[VEKeyboardMap alloc] initWithConnection: _connection];
      _serverStart = [self startOfServerClock];
      /* What is held already. */
      char keys[32];
      XQueryKeymap([_connection display], keys);
      for (int code = 0; code < 256; code++)
        _down[code] = (keys[code / 8] >> (code % 8)) & 1;
      _watcher = [[VEXWatcher alloc] initWithConnection: _connection
                                               delegate: self];
    }
  return self;
}

- (void)dealloc
{
  [self stop];
  [_map release];
  [_connection release];
  [_ignoredShortcuts release];
  [super dealloc];
}

- (void)stop
{
  [_watcher deliver];
  [_watcher stop];
  [_watcher release];
  _watcher = nil;
  if (_file != NULL)
    fclose(_file);
  _file = NULL;
}

- (VEKeyModifiers)modifiers
{
  VEKeyModifiers modifiers = 0;
  for (int code = 0; code < 256; code++)
    if (_down[code])
      modifiers |= [_map modifierOfKeyCode: code];
  return modifiers;
}

- (BOOL)thirdLevelIsDown
{
  for (int code = 0; code < 256; code++)
    if (_down[code] && [_map isThirdLevelKeyCode: code])
      return YES;
  return NO;
}

- (void)write:(VEInputEvent *)event at:(Time)time
{
  event.time = _serverStart + time / 1000.0;
  fprintf(_file, "%s\n", [[event line] UTF8String]);
  fflush(_file);
}

- (void)keyWentDown:(int)code at:(Time)time
{
  /* A key that is held repeats itself. */
  if (code < 0 || code > 255 || _down[code])
    return;
  _down[code] = YES;
  if ([_map modifierOfKeyCode: code] != 0)
    return;
  VEKeyModifiers modifiers = [self modifiers];
  /* Option may be the same key as the one for the third sign, and then it
   * is typing too. */
  VEKeyModifiers counted = [self thirdLevelIsDown]
    ? modifiers & ~VEKeyModifierOption : modifiers;
  NSString *name = [_map nameOfKeyCode: code];
  if (![VEInputEvent mayRecordKey: name modifiers: counted])
    return;
  for (VEShortcut *shortcut in _ignoredShortcuts)
    if (shortcut.modifiers == modifiers
        && [_map keyCodeForName: shortcut.key] == code)
      return;
  VEInputEvent *event = [[VEInputEvent new] autorelease];
  event.key = name;
  event.modifiers = modifiers;
  [self write: event at: time];
}

- (void)buttonWentDown:(int)button at:(Time)time
{
  /* 4 to 7 are the wheel. */
  if (button < 1 || button > 3)
    return;
  NSPoint point = [_connection pointerPosition];
  if (NSPointInRect(point, _ignoredFrame))
    return;
  VEInputEvent *event = [[VEInputEvent new] autorelease];
  event.kind = VEInputEventClick;
  event.button = button;
  event.modifiers = [self modifiers];
  event.x = point.x - _origin.x;
  event.y = point.y - _origin.y;
  if (event.x >= 0 && event.y >= 0 && event.x < _size.width
      && event.y < _size.height)
    [self write: event at: time];
}

- (void)watcher:(VEXWatcher *)watcher receivedEvent:(void *)received
{
  (void)watcher;
  Display *display = [_connection display];
  XGenericEventCookie *cookie = &((XEvent *)received)->xcookie;
  if (_file == NULL || cookie->type != GenericEvent
      || cookie->extension != _extension
      || !XGetEventData(display, cookie))
    return;
  XIRawEvent *raw = cookie->data;
  if (cookie->evtype == XI_RawKeyPress)
    [self keyWentDown: raw->detail at: raw->time];
  else if (cookie->evtype == XI_RawKeyRelease && raw->detail >= 0
           && raw->detail < 256)
    _down[raw->detail] = NO;
  else if (cookie->evtype == XI_RawButtonPress)
    [self buttonWentDown: raw->detail at: raw->time];
  XFreeEventData(display, cookie);
}

@end
