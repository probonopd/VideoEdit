/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEXConnection;

/* What VideoEdit shows on the screen around a recording. None of these
 * windows ever takes the keyboard away from the application that is
 * shown. */

/* Takes the windows of VideoEdit and its menu off the screen when it is
 * made, and puts them back with -show. */
@interface VEHiddenWindows : NSObject
- (void)show;
@end

/* A message at the top of a part of the screen: what to do with the mouse. */
@interface VECaptureMessage : NSObject

/* The frame is in pixels from the top left of the screen. */
- (void)showText:(NSString *)text within:(NSRect)frame;
- (void)hide;

@end
