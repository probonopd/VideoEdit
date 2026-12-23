/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEXConnection;

/* What the small windows around a recording have in common. */

/* A new window above all others that is seen and clicked, but never the one
 * that is typed into: that stays the one that is being shown. To be
 * released by the caller. */
NSPanel *VENewCapturePanel(NSSize size);
unsigned long VEXWindowOf(NSWindow *window);
/* How large the window is in pixels, whatever the scale of the interface
 * makes of its size in points. */
NSSize VEPixelSizeOfWindow(NSWindow *window, VEXConnection *x);
/* The window shall be at a pixel of the screen, above all others. Asking the
 * X server for it needs no knowledge of the toolkit's scale, and the toolkit
 * learns of the new place as if the user had moved the window. */
void VEMoveWindow(NSWindow *window, NSPoint pixel, VEXConnection *x);
/* Puts it on the screen at a pixel and draws it there. */
void VEShowWindow(NSWindow *window, NSPoint pixel, VEXConnection *x);
/* Cuts the corners of the window off, without a compositor. */
void VERoundWindow(NSWindow *window, double radius, VEXConnection *x);
/* Returns when the server has taken it off the screen. */
void VEHideWindow(NSWindow *window, VEXConnection *x);
