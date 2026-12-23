/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VETimelineCommand.h"
#import "VETimeline.h"

/* Multicam: the cameras of one scene lie on the video tracks V1 (the
 * storyline), V2, V3 and so on, one angle per track. Cutting to an angle
 * at a time shows that track's camera from there and hides the other
 * tracks, until the next cut: the next place after the time where a
 * clip of an angle was cut in two. The clips are split at the time so
 * that what came before stays as it was. */
@interface VECutToAngleCommand : VETimelineCommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                           angle:(NSInteger)angle
                          atTime:(double)time;

/* Whether the track of the angle has a clip at the time or later. A command
 * without one is not valid; nor is one that would change nothing because
 * the angle is shown already. */
- (BOOL)hasCamera;

@end
