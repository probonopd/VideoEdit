/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimelineCommand.h"

@class VEProject;

/* Takes everything between two times out of the film, on all tracks: clips
 * and subtitles that reach into the range are cut there. A cut inside a
 * transition ends the transition. */
@interface VERemoveRangeCommand : VETimelineCommand

/* Seconds of the film. With closesGap (Ripple Delete Range) what comes
 * later moves up on all tracks, with the subtitles and the markers, and the
 * markers in the range go to the cut. Without (Lift Range) nothing moves,
 * and the storyline, which has no empty places, gets a clip that is
 * black. */
- (instancetype)initWithProject:(VEProject *)project
                           from:(double)from
                             to:(double)to
                      closesGap:(BOOL)closesGap;

@end
