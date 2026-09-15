/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VECommandStack;

/* NSWindow answers Edit > Undo and Redo itself, through the NSUndoManager
 * it finds in the responder chain, while every edit in this application
 * is recorded on a VECommandStack. This undo manager hands those requests
 * to the stack and then sends the after-change action to the target, so
 * its owner can bring views and the engine up to date. */
@interface VECommandUndoManager : NSUndoManager

/* The stack is retained; the target is not, as it owns or outlives the
 * undo manager. */
- (instancetype)initWithCommandStack:(VECommandStack *)stack
                              target:(id)target
                         afterChange:(SEL)action;

@end
