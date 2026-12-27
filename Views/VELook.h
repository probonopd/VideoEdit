/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* What VideoEdit has to see to itself where the theme of the desktop it was
 * made for is not there. With that theme nothing here changes anything.
 *
 * GNUstep's own theme, the one built into the library, draws the rounded
 * bezel as a thin capsule under the title, so push buttons get the ordinary
 * bezel there. A theme that is loaded from a bundle is taken to draw what it
 * is asked for. */
@interface VELook : NSObject

/* YES with the theme that is built into GNUstep. */
+ (BOOL)hasBuiltInTheme;

/* The bezel of a push button with a title. */
+ (NSBezelStyle)pushButtonBezelStyle;

/* The color of six hexadecimal digits, with or without a # before them. */
+ (NSColor *)colorFromHex:(NSString *)hex;

/* A running timecode in which every digit takes the same width, so that the
 * text behind a digit that changes stays where it is. */
+ (NSAttributedString *)timecode:(NSString *)text font:(NSFont *)font;

@end
