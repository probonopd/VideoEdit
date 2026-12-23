/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController.h"

@class VEClickZoom;

/* What VideoEdit finds out about a screen recording by itself and offers
 * to do: zooms where something was clicked, and waiting taken out. */
@interface TimelineController (Suggestions)

/* The recordings that are meant, from left to right: the selected clips, or
 * that on the storyline at the playhead. Only what was recorded with
 * VideoEdit. After waiting was cut out of a recording its pieces are
 * selected, and what follows is meant for all of them. */
- (NSArray<VEClip *> *)recordingsMeant;

- (void)suggestZoomsToClicks;

- (BOOL)canRemoveZoom;
- (void)removeZoom;

- (void)suggestShorterWaiting;
/* The sounds that were recorded together with a clip, and lie under it as
 * they were recorded. */
- (NSArray<VEClip *> *)soundsRecordedWithClip:(VEClip *)clip;
/* Each place is a clip, and the begin and end in the seconds of its
 * recording; they are in the order of the film. A speed of 0 cuts them. */
- (void)shortenWaiting:(NSArray<NSArray *> *)places speed:(double)speed;

@end
