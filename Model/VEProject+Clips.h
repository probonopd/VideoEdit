/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProject.h"

@class VEInputEvents;

/* What a clip of a project is, which takes its media to tell. */
@interface VEProject (Clips) <VETimelineOwner>

- (VEMediaAsset *)assetOfClip:(VEClip *)clip;

/* A title, a photo or a held picture: it lasts for any time and has no
 * speed. */
- (BOOL)isStill:(VEClip *)clip;
- (BOOL)hasPicture:(VEClip *)clip;
- (BOOL)hasSound:(VEClip *)clip;

/* The seconds of its media; 0 for a still. */
- (double)mediaLengthOfClip:(VEClip *)clip;
/* The time of the film at which it ends when it is given a length: earlier
 * when its media is over before that. */
- (double)endOfClip:(VEClip *)clip withDuration:(double)seconds;
- (NSSize)pictureSizeOfClip:(VEClip *)clip;

/* Whether the picture has other proportions than the film. */
- (BOOL)hasOtherShape:(VEClip *)clip;
/* How far the picture can be moved, in pixels of the film: once across the
 * frame, or as far as there is more of one that covers it. */
- (NSSize)reachOfClip:(VEClip *)clip;

/* The file with the clicks and shortcuts beside a screen recording, and what
 * is in it. Nil when there is none. */
- (NSString *)eventsFileOfClip:(VEClip *)clip;
- (VEInputEvents *)eventsOfClip:(VEClip *)clip;

/* The clips on the sound tracks that were recorded together with a clip and
 * still run along with it. */
- (NSArray<VEClip *> *)soundsRecordedWithClip:(VEClip *)clip;

/* A clip of the whole media, or of a photo as long as the project says. */
- (VEClip *)clipOfAsset:(VEMediaAsset *)asset;

@end
