/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "VEGlobalShortcut.h"

/* Shows a shortcut that works in all applications. After a click the next
 * keys that are pressed become the new one; Escape leaves it as it is. Its
 * action is sent when it has changed. */
@interface VEShortcutButton : NSButton

@property (nonatomic, retain) VEShortcut *shortcut;
@property (nonatomic, readonly) BOOL isListening;

@end
