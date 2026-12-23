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

/* The clip that a zoom at the playhead would be for: the selected one when
 * it is there, or that on the storyline. Nil when there is none or too
 * little of it is left. */
- (VEClip *)clipToZoom;
/* Lets the user draw a rectangle on the picture in the viewer, which then
 * fills the frame for some seconds. */
- (void)chooseAreaToZoomTo;
- (void)zoomToArea:(NSRect)area;

/* The clip whose picture is meant at the playhead, and a mosaic over a part
 * of it that the user draws. */
- (VEClip *)clipToHideIn;
- (void)chooseAreaToHide;
- (void)hideArea:(NSRect)area;

@end
