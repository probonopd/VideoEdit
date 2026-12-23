/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEApplication.h"

@implementation VEApplication

/* Tells the windows that the pointer left them, before anything moves: they
 * compare with where things are now. The next real movement of the pointer
 * brings the tooltip of what is then below it. */
- (void)hideToolTipsExceptIn:(NSWindow *)except
{
  for (NSWindow *window in [self windows])
    if (window != except && [window isVisible])
      [window sendEvent:
        [NSEvent mouseEventWithType: NSMouseMoved
                           location: NSMakePoint(-1.0, -1.0)
                      modifierFlags: 0
                          timestamp: 0
                       windowNumber: [window windowNumber]
                            context: [window graphicsContext]
                        eventNumber: 0
                         clickCount: 0
                           pressure: 0.0]];
}

- (void)sendEvent:(NSEvent *)event
{
  NSEventType type = [event type];
  /* Tooltips float where menus do, and nothing explained is in there. */
  BOOL onToolTip = (type == NSMouseMoved || type == NSLeftMouseDown)
    && [[event window] level] == NSPopUpMenuWindowLevel;
  if (type == NSScrollWheel || onToolTip)
    [self hideToolTipsExceptIn: onToolTip ? [event window] : nil];
  [super sendEvent: event];
}

@end
