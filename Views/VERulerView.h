/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

#import "VETimelineLayout.h"

@protocol VERulerViewDelegate <NSObject>
@optional
/* Continuous while the user drags inside the ruler; t is clamped to >= 0
 * by the view. The delegate owns the actual playhead state. */
- (void)rulerView:(id)ruler requestPlayheadAtTime:(double)t;
@end

/* Time ruler above the track area: adaptive ticks/labels (SPEC 9), the
 * playhead marker and playhead scrubbing. Shares one VETimelineLayout
 * with the timeline view so both always agree on the time mapping. */
@interface VERulerView : NSView

@property (nonatomic, assign) id <VERulerViewDelegate> delegate;

/* Shared mapping; set before the view is displayed. */
@property (nonatomic, retain) VETimelineLayout *layout;

/* Current playhead position in project seconds. */
@property (nonatomic, assign) double playheadTime;

@end
