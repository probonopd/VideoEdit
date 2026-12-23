/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimelineCommand.h"

@class VEClip;
@class VEProject;

/* Another speed for clips, the same for all of them. The sound that was
 * recorded with a clip (-[VEProject soundsRecordedWithClip:]) plays as fast,
 * so that it still fits the picture; where it is longer than the clip it is
 * cut at the clip's ends first. What comes later follows. */
@interface VESpeedCommand : VETimelineCommand

/* From VESlowestSpeed to VEFastestSpeed. keepsPitch is a BOOL, or nil to
 * leave it as it is for each clip. */
- (instancetype)initWithProject:(VEProject *)project
                          clips:(NSArray<VEClip *> *)clips
                          speed:(double)speed
                     keepsPitch:(NSNumber *)keepsPitch;

/* Commands for the same clips with the same key that follow each other are
 * one step, as when a slider is dragged. */
@property (nonatomic, copy) NSString *coalescingKey;

/* Those sounds; without the clips themselves. */
+ (NSArray<VEClip *> *)soundsPlayingAlongWith:(NSArray<VEClip *> *)clips
                                    inProject:(VEProject *)project;

@end
