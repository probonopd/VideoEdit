/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEScreenPixels;

/* A connection to the X server of its own, for what the toolkit has no
 * words for: the windows of other applications, keys that work everywhere,
 * what is typed and clicked. Rectangles are in pixels of the X screen with
 * the origin at the top left, unlike those of the toolkit.
 *
 * Another application can take a window away at any moment. Everything
 * here copes with that and says "nothing" instead of ending the
 * application, which is what the X library does on an error. */
@interface VEXConnection : NSObject

/* Nil when there is no X server, for example on another display system. */
+ (instancetype)connection;

/* A Display *, for the files that speak to the X library themselves. */
@property (nonatomic, readonly) void *display;
@property (nonatomic, readonly) unsigned long root;

/* Catch errors between the two calls; the second returns the X error code
 * of the last one, 0 for none. Do not nest. */
- (void)beginCatchingErrors;
- (int)endCatchingErrors;

/* The whole of the X screen, all monitors together. */
- (NSRect)screenFrame;
/* One dictionary with "name" and "frame" (an NSValue) for each monitor. */
- (NSArray<NSDictionary *> *)monitors;

/* Where a window is, NSZeroRect when it is gone or not shown. */
- (NSRect)frameOfWindow:(unsigned long)window;
/* NO once it was closed; one that is only hidden still exists. */
- (BOOL)windowExists:(unsigned long)window;
/* Asks the server, so it is true until the server has taken it away. */
- (BOOL)isWindowVisible:(unsigned long)window;
/* The title of the window or of the one a window manager put into it. */
- (NSString *)titleOfWindow:(unsigned long)window;
/* The topmost window at a point, with its title bar if it has one. 0 for
 * the bare desktop and for windows of this process. */
- (unsigned long)windowAtPoint:(NSPoint)point;

- (NSPoint)pointerPosition;

/* The menu bar of the desktop at the upper edge of a part of the screen,
 * which is another application. NSZeroRect when there is none, or when
 * something covers it. */
- (NSRect)menuBarIn:(NSRect)monitor;
/* What is seen now. Nil on a screen that has no 8 bits for each color. */
- (VEScreenPixels *)pixelsIn:(NSRect)rect;

@end

/* The part of a rectangle on the screen with even width and height, which
 * is what video in 4:2:0 can have. */
NSRect VEEvenFrame(NSRect frame, NSRect screen);
