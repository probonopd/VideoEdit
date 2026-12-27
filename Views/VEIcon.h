/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The icons of Resources/Icons. They ship inside the application, so one
 * that is missing or cannot be read raises NSInternalInconsistencyException
 * instead of leaving a control blank. */
@interface VEIcon : NSObject

/* 32 x 32, for the toolbar. */
+ (NSImage *)toolbarIconNamed:(NSString *)name;

/* 16 x 16, for a button inside the window. */
+ (NSImage *)buttonIconNamed:(NSString *)name;

@end
