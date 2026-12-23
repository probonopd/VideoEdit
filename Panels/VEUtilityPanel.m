/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEUtilityPanel.h"

@implementation VEUtilityPanel

/* The text that a field is edited in would take the key for itself, and so
 * would a popup, which has a use for it only while its menu is open. */
- (BOOL)firstResponderWouldSwallowEscape
{
  NSResponder *first = [self firstResponder];
  if ([first isKindOfClass: [NSText class]])
    return [(NSText *)first isFieldEditor];
  if ([first isKindOfClass: [NSPopUpButton class]])
    return ![[[[(NSPopUpButton *)first menu] menuRepresentation] window]
              isVisible];
  return NO;
}

- (void)sendEvent:(NSEvent *)event
{
  if ([event type] == NSKeyDown
      && [[event charactersIgnoringModifiers] isEqualToString: @"\033"]
      && [self firstResponderWouldSwallowEscape])
    [self performClose: nil];
  else
    [super sendEvent: event];
}

/* NSPanel closes without asking the delegate, which may have a reason to
 * stay open. */
- (void)keyDown:(NSEvent *)event
{
  if ([[event charactersIgnoringModifiers] isEqualToString: @"\033"])
    [self performClose: nil];
  else
    [super keyDown: event];
}

/* Closing goes through here too. */
- (void)orderOut:(id)sender
{
  [self makeFirstResponder: nil];
  [super orderOut: sender];
}

@end
