/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEUtilityPanel.h"

@implementation VEUtilityPanel

/* The text that a field is edited in would take the key for itself. */
- (void)sendEvent:(NSEvent *)event
{
  NSResponder *first = [self firstResponder];
  if ([event type] == NSKeyDown
      && [[event charactersIgnoringModifiers] isEqualToString: @"\033"]
      && [first isKindOfClass: [NSText class]]
      && [(NSText *)first isFieldEditor])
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
