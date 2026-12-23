/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEClip;
@class VETimeline;
@class VETrack;

/* Where the moments of a track were before an edit, and where they are after
 * it. A moment is a picture of a clip, not a number of seconds: it is found
 * again by the clip and the time in its media, also when the clip was cut in
 * pieces, plays faster or lies elsewhere.
 *
 * What an edit took out has no place any more; the cut stands for it. Where
 * something else of the same length took its place, time goes on there. */
@interface VETimeMap : NSObject

/* Create it before the edit. */
- (instancetype)initWithTrack:(VETrack *)track;

/* Only the moments of one clip, wherever in the film they are afterwards. The
 * ids of the clips there are now: they cannot become parts of it. */
- (instancetype)initWithClip:(VEClip *)clip inTimeline:(VETimeline *)timeline
                      besides:(NSSet<NSString *> *)clipIDs;

/* Whether a clip of today shows some of what was there before. */
- (BOOL)holdsClipWithID:(NSString *)clipID;

/* Looks at the track as it is now; call it after the edit. */
- (void)update;

/* NO when the track was or is empty, and nothing can be found again. */
- (BOOL)isUsable;

/* Nothing of what was there is left. */
- (BOOL)isGone;

/* Where a time is now. What lies behind the last clip keeps its distance to
 * it. The flag, which can be NULL, says that the moment was taken out. */
- (double)timeNow:(double)time wasCut:(BOOL *)wasCut;

/* How long what was between two times takes now. */
- (double)lengthNowFrom:(double)from to:(double)to;

@end
