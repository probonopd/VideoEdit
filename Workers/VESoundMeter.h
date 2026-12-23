/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VESoundInput;

/* Listens to a microphone without recording it, so that the user sees that
 * it is the right one and loud enough before the recording starts. */
@interface VESoundMeter : NSObject

/* The microphone to listen to; nil, and nothing is open. */
@property (nonatomic, strong) VESoundInput *input;
/* The peak level in dB, -INFINITY for silence. */
@property (nonatomic, readonly) double level;
/* The microphone could not be opened, or went away. */
@property (nonatomic, readonly) BOOL hasFailed;

@end
