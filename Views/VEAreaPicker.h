/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEViewerFrameView;

/* Lies over the picture of the viewer until the user has drawn a rectangle
 * on it. With keepsShape it has the shape of the picture and shows exactly what
 * will be seen; a mere click means the half of the picture around that place, a quarter of it otherwise. */
@interface VEAreaPicker : NSView

/* The block gets the area in parts of the picture from its top left, and
 * is not called when the user leaves with Escape. One picker at a time. */
+ (void)pickAreaOf:(VEViewerFrameView *)view
           message:(NSString *)message
        keepsShape:(BOOL)keepsShape
        completion:(void (^)(NSRect area))completion;

+ (void)cancel;

@end
