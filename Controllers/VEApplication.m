/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEApplication.h"
#import "VENumberText.h"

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

/* What Tab goes to may be out of sight in a scrolled part of the window. */
- (void)scrollToFocusOf:(NSWindow *)window
{
  id focus = [window firstResponder];
  if ([focus isKindOfClass: [NSTextView class]] && [focus isFieldEditor])
    focus = [focus delegate];
  if ([focus isKindOfClass: [NSControl class]])
    [focus scrollRectToVisible: NSInsetRect([focus bounds], -4.0, -4.0)];
}

- (void)selectWholeNumberIn:(NSWindow *)window
{
  id editor = [window firstResponder];
  if (![editor isKindOfClass: [NSText class]] || ![editor isFieldEditor])
    return;
  NSRange word = [editor selectedRange];
  NSRange number = [VENumberText rangeOfNumberInString: [editor string]
                                           clickedWord: word];
  if (!NSEqualRanges(number, word))
    [editor setSelectedRange: number];
}

- (void)sendEvent:(NSEvent *)event
{
  NSEventType type = [event type];
  /* Tooltips float where menus do, and nothing explained is in there. */
  BOOL onToolTip = (type == NSMouseMoved || type == NSLeftMouseDown)
    && [[event window] level] == NSPopUpMenuWindowLevel;
  if (type == NSScrollWheel || onToolTip)
    [self hideToolTipsExceptIn: onToolTip ? [event window] : nil];
  BOOL tab = type == NSKeyDown
    && ([[event charactersIgnoringModifiers] isEqualToString: @"\t"]
        || [[event charactersIgnoringModifiers] isEqualToString: @"\031"]);
  /* Tab goes to every control: windows that were filled or rebuilt after
   * they came up have no order of their own, or that of controls that are
   * gone. */
  if (tab)
    [[event window] recalculateKeyViewLoop];
  [super sendEvent: event];
  /* The click is over when the event was handled. */
  if (type == NSLeftMouseDown && [event clickCount] == 2)
    [self selectWholeNumberIn: [event window]];
  if (tab)
    [self scrollToFocusOf: [event window]];
}

@end
