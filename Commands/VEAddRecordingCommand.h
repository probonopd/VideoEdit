/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VECommandStack.h"

@class VEProject;
@class VEMediaAsset;
@class VEClip;

/* Puts a voice-over into the library and under the film in one step. It
 * goes on the first sound track that has nothing at that time, or on a new
 * one: on top of the music neither could be moved without the other. */
@interface VEAddRecordingCommand : VECommand

- (instancetype)initWithProject:(VEProject *)project
                          asset:(VEMediaAsset *)asset
                         atTime:(double)time;

@property (nonatomic, readonly) VEClip *clip;

@end
