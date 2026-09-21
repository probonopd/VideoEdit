/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VECommandStack.h"

@class VETimeline;
@class VETrack;

/* An undoable change to what a track does to its sound: its gain, where
 * it sits between the speakers, whether it is muted or soloed, and how
 * tall its row is. The clips on the track are not part of it, so undo
 * never puts a clip back that the user moved meanwhile. */
@interface VETrackStateCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                         trackID:(NSString *)trackID
                            name:(NSString *)name
                        mutation:(void (^)(VETrack *track))mutation;

@end
