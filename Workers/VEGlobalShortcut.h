/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEInputEvents.h"

/* A shortcut as it is kept in the preferences: "control+command+Escape",
 * the modifiers and the X name of the key. */
@interface VEShortcut : NSObject

@property (nonatomic, readonly) VEKeyModifiers modifiers;
@property (nonatomic, readonly, copy) NSString *key;

+ (instancetype)shortcutWithKey:(NSString *)key
                      modifiers:(VEKeyModifiers)modifiers;
/* Nil when the text is not one, or one without Control, Option or Command:
 * that would take a key away from typing. Function keys may stand alone. */
+ (instancetype)shortcutFromString:(NSString *)text;

- (NSString *)stringValue;
/* As the menus write it. */
- (NSString *)notation;

@end

/* Shortcuts that work in every application while they are registered. */
@interface VEGlobalShortcuts : NSObject

/* The action is sent on the main thread and gets this object. */
- (instancetype)initWithTarget:(id)target;

/* NO when another application has that shortcut already, or no key of this
 * keyboard fits. */
- (BOOL)registerShortcut:(VEShortcut *)shortcut action:(SEL)action;

- (void)unregisterAll;

@end
