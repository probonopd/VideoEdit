/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VECommandStack.h"

@class VEProject;

/* Gives the film another frame size or frame rate. Every clip is adapted to
 * the new frame in the same step, see VEClip+Frame. */
@interface VESetFormatCommand : VECommand

/* An empty size or a rate of 0 keeps what the film has. */
- (instancetype)initWithProject:(VEProject *)project
                      frameSize:(NSSize)frameSize
                            fps:(double)fps
                           name:(NSString *)name;

@end
