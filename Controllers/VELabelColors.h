/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The colours a clip can be labelled with, offered the same way by the
 * View menu and the inspector. Each item carries the colour as upper-case
 * hex in its represented object, none for "no label", so what an item
 * means never depends on its translated title. */
@interface VELabelColors : NSObject

+ (void)addChoicesToMenu:(NSMenu *)menu target:(id)target action:(SEL)action;

@end
