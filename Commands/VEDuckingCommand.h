/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VECommandStack.h"

@class VETimeline;
@class VEClip;

/* Command to enable or modify audio ducking on a clip (SPEC 20).
 * Ducking causes background audio clips to reduce their volume while
 * the target clip is playing on the timeline. */
@interface VEDuckingCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                     duckEnabled:(BOOL)enabled
                        reduction:(double)reduction
              transitionDuration:(double)transitionDuration;

@end
