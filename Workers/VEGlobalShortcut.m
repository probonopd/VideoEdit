/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEGlobalShortcut.h"
#import "VEKeyboardMap.h"
#import "VEXConnection.h"
#import "VEXWatcher.h"

#include <X11/Xlib.h>
#include <X11/keysym.h>

static NSString * const kModifierNames[] = {
  @"control", @"option", @"shift", @"command"
};

@implementation VEShortcut

@synthesize modifiers = _modifiers;
@synthesize key = _key;

+ (instancetype)shortcutWithKey:(NSString *)key
                      modifiers:(VEKeyModifiers)modifiers
{
  BOOL alone = [key length] >= 2 && [key characterAtIndex: 0] == 'F'
    && [[key substringFromIndex: 1] intValue] > 0;
  if ([key length] == 0
      || ((modifiers & ~VEKeyModifierShift) == 0 && !alone))
    return nil;
  VEShortcut *shortcut = [[[self alloc] init] autorelease];
  shortcut->_key = [key copy];
  shortcut->_modifiers = modifiers;
  return shortcut;
}

+ (instancetype)shortcutFromString:(NSString *)text
{
  NSArray<NSString *> *parts = [text componentsSeparatedByString: @"+"];
  VEKeyModifiers modifiers = 0;
  for (NSUInteger i = 0; i + 1 < [parts count]; i++)
    {
      VEKeyModifiers modifier = 0;
      for (int m = 0; m < 4; m++)
        if ([parts[i] isEqualToString: kModifierNames[m]])
          modifier = 1u << m;
      if (modifier == 0)
        return nil;
      modifiers |= modifier;
    }
  return [self shortcutWithKey: [parts lastObject] modifiers: modifiers];
}

- (void)dealloc
{
  [_key release];
  [super dealloc];
}

- (NSString *)stringValue
{
  NSMutableArray *parts = [NSMutableArray array];
  for (int m = 0; m < 4; m++)
    if (_modifiers & (1u << m))
      [parts addObject: kModifierNames[m]];
  [parts addObject: _key];
  return [parts componentsJoinedByString: @"+"];
}

- (NSString *)notation
{
  return [VEInputEvent notationForKey: _key modifiers: _modifiers];
}

@end

@interface VEGlobalShortcuts () <VEXWatcherDelegate>
@end

@implementation VEGlobalShortcuts
{
  id _target;
  VEXConnection *_connection;
  VEKeyboardMap *_map;
  VEXWatcher *_watcher;
  /* Key code and mask, and the action. */
  NSMutableArray<NSArray *> *_grabs;
}

- (instancetype)initWithTarget:(id)target
{
  self = [super init];
  if (self != nil)
    {
      _target = target;
      _grabs = [NSMutableArray new];
      _connection = [[VEXConnection connection] retain];
      if (_connection != nil)
        _map = [[VEKeyboardMap alloc] initWithConnection: _connection];
    }
  return self;
}

- (void)dealloc
{
  [self unregisterAll];
  [_grabs release];
  [_map release];
  [_connection release];
  [super dealloc];
}

/* Caps Lock and Num Lock are modifiers for the X server; a grab without
 * them would not work while one of them is on. */
- (NSArray<NSNumber *> *)lockMasks
{
  Display *display = [_connection display];
  NSMutableArray<NSNumber *> *locks =
    [NSMutableArray arrayWithObject: @(LockMask)];
  XModifierKeymap *map = XGetModifierMapping(display);
  KeySym symbols[] = { XK_Num_Lock, XK_Scroll_Lock };
  for (int s = 0; s < 2; s++)
    {
      KeyCode lock = XKeysymToKeycode(display, symbols[s]);
      for (int i = 0; i < 8 * map->max_keypermod; i++)
        if (lock != 0 && map->modifiermap[i] == lock)
          [locks addObject: @(1u << (i / map->max_keypermod))];
    }
  XFreeModifiermap(map);
  NSMutableSet<NSNumber *> *all = [NSMutableSet setWithObject: @0u];
  for (NSNumber *lock in locks)
    for (NSNumber *mask in [all allObjects])
      [all addObject: @([mask unsignedIntValue] | [lock unsignedIntValue])];
  return [all allObjects];
}

- (BOOL)registerShortcut:(VEShortcut *)shortcut action:(SEL)action
{
  unsigned int mask = 0;
  if (_connection == nil || shortcut == nil)
    return NO;
  int code = [_map keyCodeForName: shortcut.key];
  if (code == 0 || ![_map mask: &mask forModifiers: shortcut.modifiers])
    return NO;
  Display *display = [_connection display];
  NSArray<NSNumber *> *locks = [self lockMasks];
  [_connection beginCatchingErrors];
  for (NSNumber *lock in locks)
    XGrabKey(display, code, mask | [lock unsignedIntValue],
             [_connection root], False, GrabModeAsync, GrabModeAsync);
  if ([_connection endCatchingErrors] != 0)
    {
      [_connection beginCatchingErrors];
      for (NSNumber *lock in locks)
        XUngrabKey(display, code, mask | [lock unsignedIntValue],
                   [_connection root]);
      [_connection endCatchingErrors];
      return NO;
    }
  [_grabs addObject: @[ @(code), @(mask), NSStringFromSelector(action) ]];
  if (_watcher == nil)
    _watcher = [[VEXWatcher alloc] initWithConnection: _connection
                                             delegate: self];
  return YES;
}

- (void)unregisterAll
{
  [_watcher stop];
  [_watcher release];
  _watcher = nil;
  if ([_grabs count] == 0)
    return;
  [_connection beginCatchingErrors];
  XUngrabKey([_connection display], AnyKey, AnyModifier, [_connection root]);
  [_connection endCatchingErrors];
  [_grabs removeAllObjects];
}

- (void)watcher:(VEXWatcher *)watcher receivedEvent:(void *)received
{
  (void)watcher;
  XEvent *event = received;
  if (event->type != KeyPress)
    return;
  for (NSArray *grab in [[_grabs copy] autorelease])
    {
      unsigned int mask = [grab[1] unsignedIntValue];
      unsigned int relevant = ShiftMask | ControlMask | mask;
      if ([grab[0] unsignedIntValue] == event->xkey.keycode
          && (event->xkey.state & relevant) == mask)
        [_target performSelector: NSSelectorFromString(grab[2])
                      withObject: self];
    }
}

@end
