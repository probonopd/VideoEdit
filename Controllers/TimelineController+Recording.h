/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController.h"

/* What can be made afterwards from the clicks and shortcuts that VideoEdit
 * wrote down beside a screen recording. */
@interface TimelineController (Recording)

/* The file beside the clip's media; nil when there is none. */
- (NSString *)eventsFileOfClip:(VEClip *)clip;

/* Why there can be no captions for the selected clip, for the interface;
 * nil when there can. */
- (NSString *)reasonAgainstKeystrokeCaptions;
- (void)addKeystrokeCaptionsToSelectedClip;

@end
