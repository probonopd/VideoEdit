/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEInputEvents.h"
#import "VEXConnection.h"

/* Which physical key is Command, Option and so on. That is a setting of the
 * desktop (GSFirstCommandKey and its relatives), not a property of the
 * keyboard: usually the key labeled Alt is Command. */
@interface VEKeyboardMap : NSObject

- (instancetype)initWithConnection:(VEXConnection *)connection;

/* The modifier that a key is, 0 for one that is none. */
- (VEKeyModifiers)modifierOfKeyCode:(int)keyCode;
/* YES for the key that reaches the third sign on a key, as in "@" on many
 * European keyboards. What is typed with it is plain typing. */
- (BOOL)isThirdLevelKeyCode:(int)keyCode;
/* The X name of what a key types without any modifier. */
- (NSString *)nameOfKeyCode:(int)keyCode;

/* The X modifier masks to grab for these modifiers, NO when one of them is
 * on no key. */
- (BOOL)mask:(unsigned int *)mask forModifiers:(VEKeyModifiers)modifiers;
- (int)keyCodeForName:(NSString *)name;

@end
