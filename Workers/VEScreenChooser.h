/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VECaptureSource.h"

/* Four thin windows around a part of the screen, just outside of it, so
 * that they are not in a recording of it. */
@interface VEScreenOutline : NSObject
/* Nil without an X server. */
- (instancetype)init;
- (void)showAround:(NSRect)frame;
- (void)hide;
@end

/* Lets the user show with the mouse what is to be recorded. Both return
 * when the choice is made; Escape or the right button gives nil. */
@interface VEScreenChooser : NSObject
/* A click on a window, which is outlined while the pointer is over it. */
+ (VECaptureSource *)chooseWindow;
/* A rectangle drawn with the mouse. */
+ (VECaptureSource *)chooseArea;
@end
