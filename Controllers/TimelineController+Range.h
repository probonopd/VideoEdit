/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController.h"

/* The In and Out points of the film and what is done with the range between
 * them. While the viewer shows media of the library they are those of the
 * media, the same that Set In and Set Out set. */
@interface TimelineController (Range)

/* At the playhead; again at the same place takes the point away. */
- (void)markIn:(id)sender;
- (void)markOut:(id)sender;
- (void)clearInAndOut:(id)sender;

/* Both take everything on all tracks out; the first closes the gap. */
- (void)rippleDeleteRange:(id)sender;
- (void)liftRange:(id)sender;

/* Why one of the actions above cannot be done now, or nil. */
- (NSString *)reasonAgainstRangeAction:(SEL)action;

@end
