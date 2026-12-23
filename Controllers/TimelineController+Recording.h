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
/* Scrolls to the track that they are on. */
- (void)showCaptions;

/* The clip that a zoom would be for: the selected one, or else that on the
 * storyline at the playhead. When the playhead is not over the selected clip
 * it goes to its beginning as soon as the zoom is asked for. Nil when there
 * is none or too little of it is left. */
- (VEClip *)clipToZoom;
/* Lets the user draw a rectangle on the picture in the viewer, which then
 * fills the frame for some seconds. */
- (void)chooseAreaToZoomTo;
- (void)zoomToArea:(NSRect)area;

/* The clip whose picture is meant, found in the same way, and a mosaic over
 * a part of it that the user draws. All selected clips get it, so that a
 * recording in several pieces is treated as one. */
- (VEClip *)clipToHideIn;
/* And the moment of the film at which it is shown for that. */
- (VEClip *)clipToHideInAtTime:(double *)time;
/* Hides from the playhead on, and cuts a clip there; or in all of them. */
- (void)chooseAreaToHideFromPlayhead:(BOOL)fromPlayhead;
- (void)hideArea:(NSRect)area fromPlayhead:(BOOL)fromPlayhead;

@end
