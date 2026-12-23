/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController.h"

/* While the edge of a clip is dragged the viewer shows the picture that it
 * would begin or end with, also what was cut off and comes back. */
@interface TimelineController (Trimming)

/* The clip alone and as long as its media allows, without its fades, so
 * that every picture an edge can be moved to is in it; begins gets the time
 * in the film that its beginning stands for. nil for what has no moving
 * pictures. */
- (VEProject *)projectForTrimmingClip:(VEClip *)clip begins:(double *)begins;

@end
