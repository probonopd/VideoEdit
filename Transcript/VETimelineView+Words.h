/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimelineView.h"

/* What is said, written along the lower edge of the clips in which it is
 * said, as soon as the timeline is zoomed in far enough to read it. */
@interface VETimelineView (Words)

/* Answers the height that it took from the clip, 0 when there are no words
 * or no room for them. */
- (CGFloat)drawWordsOfClip:(VEClip *)clip inRect:(NSRect)rect;

/* What is written on a clip between two places, @[ text, x ] each. */
- (NSArray<NSArray *> *)wordsOfClip:(VEClip *)clip from:(CGFloat)left
                                 to:(CGFloat)right;

@end
