/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip.h"

@class VETitleTemplate;

@interface VEClip (Titles)

/* A title in a style, for a frame of this height: the sizes of the styles
 * are those for 1080 lines. */
+ (VEClip *)titleWithText:(NSString *)text
                  seconds:(double)seconds
                    style:(VETitleTemplate *)style
              frameHeight:(double)height;

/* The look of a title becomes that of the style; its words stay. */
- (void)takeStyle:(VETitleTemplate *)style frameHeight:(double)height;

/* Some keys of the title change, NSNull takes one away. */
- (void)changeTitle:(NSDictionary *)changes;

@end
