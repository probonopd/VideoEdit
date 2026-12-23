/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip.h"

@class VEInputEvents;

/* A zoom that is worth having because something was clicked there. */
@interface VEClickZoom : NSObject

/* When it begins, in seconds of the film, and how long it shows the area,
 * not counting the ways there and back. */
@property (nonatomic, assign) double time;
@property (nonatomic, assign) double seconds;
/* In parts of the frame from its top left. */
@property (nonatomic, assign) NSRect area;
/* How many clicks it shows. */
@property (nonatomic, assign) NSUInteger clicks;

/* One zoom for clicks that follow each other closely and fit into one
 * picture, as if a hand on the camera had stayed there. None where the
 * clip is zoomed already. The factor says how much is enlarged. */
+ (NSArray<VEClickZoom *> *)zoomsForClip:(VEClip *)clip
                                  events:(VEInputEvents *)events
                                  factor:(double)factor
                               frameSize:(NSSize)frameSize;

@end
