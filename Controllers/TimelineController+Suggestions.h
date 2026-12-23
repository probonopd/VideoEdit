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

/* The recording that is meant: the selected clip, or that on the storyline
 * at the playhead. Nil when it was not made with VideoEdit. */
- (VEClip *)recordingAtPlayhead;

- (void)suggestZoomsToClicks;
- (void)addZooms:(NSArray<VEClickZoom *> *)zooms
          toClip:(VEClip *)clip;

- (BOOL)canRemoveZoom;
- (void)removeZoom;

- (void)suggestShorterWaiting;
/* The sounds that were recorded together with a clip, and lie under it as
 * they were recorded. */
- (NSArray<VEClip *> *)soundsRecordedWithClip:(VEClip *)clip;
/* The ranges are of the recording. A speed of 0 cuts them. */
- (void)shortenWaiting:(NSArray<NSArray<NSNumber *> *> *)ranges
                ofClip:(VEClip *)clip
                 speed:(double)speed;

@end
