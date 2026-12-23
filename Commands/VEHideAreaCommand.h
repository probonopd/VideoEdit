/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimelineCommand.h"

@class VEEffect;

/* Puts an effect that hides a part of the picture on some clips, from a
 * moment of the film on: a clip that is under way then is cut there, and
 * the effect is on the part behind the cut. */
@interface VEHideAreaCommand : VETimelineCommand

/* A time of 0 means all of the clips. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                         clipIDs:(NSArray<NSString *> *)clipIDs
                          effect:(VEEffect *)effect
                          atTime:(double)time;

/* The clips that have the effect, once it is done. */
@property (nonatomic, readonly) NSArray<NSString *> *hiddenClipIDs;

@end
