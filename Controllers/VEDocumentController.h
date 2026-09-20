/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* VideoEdit's document controller. Create it before anything asks for
 * +[NSDocumentController sharedDocumentController], so that it is the
 * shared one. */
@interface VEDocumentController : NSDocumentController
@end
