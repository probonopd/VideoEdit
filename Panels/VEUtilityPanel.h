/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* A panel beside the project window. Escape closes it, also while a field
 * is typed in; what was typed is kept however the panel is closed. */
@interface VEUtilityPanel : NSPanel
@end
