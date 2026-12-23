/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ViewerController.h"

@interface ViewerController (Area)

/* Lets the user draw a rectangle on the picture that is shown. See
 * VEAreaPicker for what the block gets. */
- (void)chooseAreaWithMessage:(NSString *)message
                   keepsShape:(BOOL)keepsShape
                   completion:(void (^)(NSRect area))completion;

@end
