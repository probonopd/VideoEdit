/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VECommandStack.h"

@class VETimeline;
@class VEClip;

/* Generic undoable clip mutation for inspector-style edits that have no
 * dedicated command class (motion presets, mute, adding/removing effects).
 * The whole serialized clip state is captured once before the first
 * mutation, so undo/redo always round-trips through the same snapshot and
 * coalescing-style replays cannot accumulate drifted values. */
@interface VEClipStateCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                            name:(NSString *)name
                        mutation:(void (^)(VEClip *clip))mutation;

/* Set by controls that send a stream of values, such as a slider being
 * dragged: commands with the same key on the same clip merge into one undo
 * step. nil, the default, never merges. */
@property (nonatomic, copy) NSString *coalescingKey;

@end
