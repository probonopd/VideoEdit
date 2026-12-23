/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEShortcutButton.h"
#import "VEKeyboardMap.h"
#import "VEXConnection.h"
#import "VEXWatcher.h"

#include <X11/Xlib.h>

/* The keyboard is not kept from others for longer than this. */
static const NSTimeInterval kListenSeconds = 8.0;

@interface VEShortcutButton () <VEXWatcherDelegate>
@end

@implementation VEShortcutButton
{
  VEShortcut *_shortcut;
  VEXConnection *_connection;
  VEKeyboardMap *_map;
  VEXWatcher *_watcher;
}

- (void)dealloc
{
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  [_watcher stop];
  [_watcher release];
  [_map release];
  [_connection release];
  [_shortcut release];
  [super dealloc];
}

- (VEShortcut *)shortcut
{
  return _shortcut;
}

- (void)setShortcut:(VEShortcut *)shortcut
{
  [shortcut retain];
  [_shortcut release];
  _shortcut = shortcut;
  [self setTitle: [shortcut notation] ?: @""];
}

- (BOOL)isListening
{
  return _watcher != nil;
}

- (void)mouseDown:(NSEvent *)event
{
  (void)event;
  if ([self isListening])
    [self endListening];
  else if ([self isEnabled])
    [self beginListening];
}

/* The keys are taken from the X server: the menu would act on a shortcut
 * that it has before this button sees it. */
- (void)beginListening
{
  _connection = [[VEXConnection connection] retain];
  if (_connection == nil
      || XGrabKeyboard([_connection display], [_connection root], False,
                       GrabModeAsync, GrabModeAsync, CurrentTime)
           != GrabSuccess)
    {
      NSBeep();
      [_connection release];
      _connection = nil;
      return;
    }
  _map = [[VEKeyboardMap alloc] initWithConnection: _connection];
  _watcher = [[VEXWatcher alloc] initWithConnection: _connection
                                           delegate: self];
  [self setTitle: _(@"Press the keys...")];
  [self performSelector: @selector(endListening) withObject: nil
             afterDelay: kListenSeconds];
}

- (void)endListening
{
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  [_watcher stop];
  [_watcher autorelease];
  _watcher = nil;
  [_map release];
  _map = nil;
  /* The keyboard is free again with the end of the connection. */
  if (_connection != nil)
    {
      XUngrabKeyboard([_connection display], CurrentTime);
      XSync([_connection display], False);
    }
  [_connection release];
  _connection = nil;
  [self setTitle: [_shortcut notation] ?: @""];
}

- (void)watcher:(VEXWatcher *)watcher receivedEvent:(void *)received
{
  (void)watcher;
  XEvent *event = received;
  if (event->type != KeyPress || _map == nil
      || [_map modifierOfKeyCode: event->xkey.keycode] != 0)
    return;
  char keys[32];
  VEKeyModifiers modifiers = 0;
  XQueryKeymap([_connection display], keys);
  for (int code = 0; code < 256; code++)
    if ((keys[code / 8] >> (code % 8)) & 1)
      modifiers |= [_map modifierOfKeyCode: code];
  NSString *key = [_map nameOfKeyCode: event->xkey.keycode];
  VEShortcut *shortcut = [VEShortcut shortcutWithKey: key
                                           modifiers: modifiers];
  if (shortcut == nil && ![key isEqualToString: @"Escape"])
    {
      NSBeep();
      return;
    }
  if (shortcut != nil)
    self.shortcut = shortcut;
  [self endListening];
  if (shortcut != nil)
    [self sendAction: [self action] to: [self target]];
}

@end
