/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEKeyboardMap.h"

#include <X11/Xlib.h>
#include <X11/XKBlib.h>
#include <X11/keysym.h>

@implementation VEKeyboardMap
{
  VEXConnection *_connection;
  VEKeyModifiers _modifiers[256];
}

/* A setting like "Alt_L"; the name of no key switches the function off. */
static KeySym Setting(NSString *name, KeySym otherwise)
{
  id value = [[NSUserDefaults standardUserDefaults] objectForKey: name];
  if (![value isKindOfClass: [NSString class]])
    return otherwise;
  return XStringToKeysym([value UTF8String]);
}

- (void)addKeySym:(KeySym)symbol as:(VEKeyModifiers)modifier
{
  if (symbol == NoSymbol)
    return;
  KeyCode code = XKeysymToKeycode([_connection display], symbol);
  if (code != 0)
    _modifiers[code] = modifier;
}

- (instancetype)initWithConnection:(VEXConnection *)connection
{
  self = [super init];
  if (self != nil)
    {
      _connection = [connection retain];
      /* The same settings with the same meaning when they are missing as
       * for the windows of the toolkit. */
      [self addKeySym: Setting(@"GSFirstAlternateKey", XK_Alt_R)
                   as: VEKeyModifierOption];
      [self addKeySym: Setting(@"GSSecondAlternateKey", NoSymbol)
                   as: VEKeyModifierOption];
      [self addKeySym: Setting(@"GSFirstControlKey", XK_Control_L)
                   as: VEKeyModifierControl];
      [self addKeySym: Setting(@"GSSecondControlKey", XK_Control_R)
                   as: VEKeyModifierControl];
      [self addKeySym: Setting(@"GSFirstCommandKey", XK_Alt_L)
                   as: VEKeyModifierCommand];
      [self addKeySym: Setting(@"GSSecondCommandKey", NoSymbol)
                   as: VEKeyModifierCommand];
      [self addKeySym: XK_Shift_L as: VEKeyModifierShift];
      [self addKeySym: XK_Shift_R as: VEKeyModifierShift];
    }
  return self;
}

- (void)dealloc
{
  [_connection release];
  [super dealloc];
}

- (KeySym)symbolOfKeyCode:(int)keyCode
{
  XkbStateRec state;
  int group = 0;
  if (XkbGetState([_connection display], XkbUseCoreKbd, &state) == Success)
    group = state.group;
  KeySym symbol = XkbKeycodeToKeysym([_connection display], keyCode, group, 0);
  return symbol != NoSymbol ? symbol
    : XkbKeycodeToKeysym([_connection display], keyCode, 0, 0);
}

- (VEKeyModifiers)modifierOfKeyCode:(int)keyCode
{
  return keyCode >= 0 && keyCode < 256 ? _modifiers[keyCode] : 0;
}

- (BOOL)isThirdLevelKeyCode:(int)keyCode
{
  KeySym symbol = [self symbolOfKeyCode: keyCode];
  return symbol == XK_ISO_Level3_Shift || symbol == XK_Mode_switch
    || symbol == XK_ISO_Level5_Shift;
}

- (NSString *)nameOfKeyCode:(int)keyCode
{
  const char *name = XKeysymToString([self symbolOfKeyCode: keyCode]);
  return name != NULL ? [NSString stringWithUTF8String: name] : nil;
}

- (int)keyCodeForName:(NSString *)name
{
  KeySym symbol = XStringToKeysym([name UTF8String]);
  return symbol == NoSymbol ? 0
    : XKeysymToKeycode([_connection display], symbol);
}

- (BOOL)mask:(unsigned int *)mask forModifiers:(VEKeyModifiers)modifiers
{
  XModifierKeymap *map = XGetModifierMapping([_connection display]);
  VEKeyModifiers found = 0;
  *mask = 0;
  for (int i = 0; i < 8; i++)
    for (int k = 0; k < map->max_keypermod; k++)
      {
        KeyCode code = map->modifiermap[i * map->max_keypermod + k];
        VEKeyModifiers modifier = code != 0 ? _modifiers[code] : 0;
        if ((modifier & modifiers) != 0 && (modifier & found) == 0)
          {
            *mask |= 1u << i;
            found |= modifier;
          }
      }
  XFreeModifiermap(map);
  return found == modifiers;
}

@end
