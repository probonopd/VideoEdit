/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip.h"

@class VEInputEvents;

/* Captions for the shortcuts that were pressed during a recording: title
 * clips in the style "Keystroke". */
@interface VEClip (Keystrokes)

- (BOOL)isKeystrokeCaption;

/* When this clip shows a moment of its media, NAN when it does not. */
- (double)timelineTimeAtSourceTime:(double)time;

/* The captions of what this clip shows of the recording, at the places of
 * the film where the keys were pressed. */
- (NSArray<VEClip *> *)keystrokeCaptionsFromEvents:(VEInputEvents *)events
                                       frameHeight:(double)height;

@end
