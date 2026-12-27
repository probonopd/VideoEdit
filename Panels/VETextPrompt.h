/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Asks for one line of text, for the places where there is nowhere on
 * screen to type it (naming a marker, for instance). GNUstep's NSAlert
 * has no accessory view, so this is a small panel of its own. */
@interface VETextPrompt : NSObject

/* Returns what the user typed, or nil when the panel was cancelled. The
 * tooltip says what the text is for. */
+ (NSString *)runWithTitle:(NSString *)title
                     label:(NSString *)label
                      text:(NSString *)text
                   toolTip:(NSString *)toolTip
                    button:(NSString *)button;

@end
