/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController.h"

/* Color correction that measures the picture instead of asking for
 * numbers. What it finds is an effect with lift, gamma and gain like any
 * other, so that it can be changed, switched off and taken out. */
@interface TimelineController (Color)

/* Why the selected clips cannot take the colors of the clip before them on
 * the storyline, or nil. */
- (NSString *)reasonAgainstMatchingColor;
- (void)matchColorToPreviousClip;

/* The selected clip when it is at the playhead, or that on the storyline. */
- (VEClip *)clipToBalance;
- (void)chooseAreaToBalance;
/* The area of the frame, in parts from its top left, is gray or white in
 * reality. */
- (void)balanceWhiteWithArea:(NSRect)area;

@end
