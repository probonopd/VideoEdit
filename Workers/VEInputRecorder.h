/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEInputEvents.h"
#import "VEGlobalShortcut.h"

/* Writes down what is clicked and which shortcuts are pressed in any
 * application, for as long as it exists. Plain typing never reaches
 * anything but the memory of this object, and that only as "a key is
 * down". */
@interface VEInputRecorder : NSObject

/* The frame is what is recorded of the screen. Nil when the X server
 * cannot tell about input. */
- (instancetype)initWithFile:(NSString *)path frame:(NSRect)frame;

/* Where the picture is now, for a window that moves. */
@property (nonatomic, assign) NSPoint origin;

/* Where the control of the recording is on the screen: what is clicked there
 * is not part of the demonstration. */
@property (nonatomic, assign) NSRect ignoredFrame;

/* The shortcuts that work the recording itself. */
@property (nonatomic, copy) NSArray<VEShortcut *> *ignoredShortcuts;

- (void)stop;

@end
