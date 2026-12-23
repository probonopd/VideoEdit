/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The toolkit takes a tooltip down when the pointer leaves what it explains.
 * It does not notice when that scrolls away under a pointer that rests, or
 * when the pointer jumps onto the tooltip itself, which then also takes the
 * click. This application takes it down in both cases. It also keeps Tab
 * going through all controls of a window whose content was rebuilt.
 *
 * While a dialog waits for an answer, the menus and their shortcuts reach the
 * dialog and the application itself (Copy in its text field, Quit), but not
 * the film behind it. The menu bar does not know about dialogs, and the
 * delegate would pass every command on to the project in front.
 *
 * A double click in a number takes all of it, not the digits on one side of
 * the decimal separator. */
@interface VEApplication : NSApplication
@end
