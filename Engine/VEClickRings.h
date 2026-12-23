/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEClip;
@class VEEffect;
@class VEInputEvents;

/* The rings around the pointer where it was clicked in a recording, as a
 * script of the format that FFmpeg's subtitle filter draws. */
@interface VEClickRings : NSObject

/* The times count from the clip's first frame and follow its trims and its
 * speed; a ring itself always takes the same time. Nil when the clip shows
 * no click. */
+ (NSString *)scriptForClip:(VEClip *)clip
                     events:(VEInputEvents *)events
                     effect:(VEEffect *)effect;

@end
