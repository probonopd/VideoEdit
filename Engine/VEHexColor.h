/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The model keeps colours as "#RRGGBB" (or "#RRGGBBAA") so that it needs
 * no AppKit; everything that shows or picks one converts here, rather
 * than each panel carrying its own pair of converters. */
NSColor *VEColorFromHexString(NSString *hex);
NSString *VEHexStringFromColor(NSColor *color);
