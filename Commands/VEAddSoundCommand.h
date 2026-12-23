/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECommandStack.h"
#import "VETimeline.h"

@class VEClip;

/* Puts clips under the film as sound, one after the other from a time on:
 * on the given track if it has nothing there, else on the first sound track
 * that is free, else on a new one. On top of each other neither sound could
 * be seen or moved without the other. */
@interface VEAddSoundCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips
                preferredTrackID:(NSString *)trackID
                          atTime:(double)time
                            name:(NSString *)name;

/* The kind of track to use when the given one is not free: the sound tracks
 * unless told otherwise. Titles over each other cannot be read either. */
@property (nonatomic, assign) VETrackKind trackKind;

@end
