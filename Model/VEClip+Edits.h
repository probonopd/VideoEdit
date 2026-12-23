/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip.h"

/* Slower or faster than this no clip plays. */
extern const double VESlowestSpeed;
extern const double VEFastestSpeed;
/* A clip that is shorter than this can hardly be seen or taken hold of. */
extern const double VEShortestClip;
/* Beyond this a title, a photo or a held picture does not last. */
extern const double VELongestStill;

/* What is done to one clip, whoever asks for it: a menu, the inspector or an
 * assistant. For the mutation block of a command. */
@interface VEClip (Edits)

/* One speed for the whole clip. A speed that changes on the way would win
 * over it and goes; nil keeps what the clip does with the pitch. */
- (void)playAtSpeed:(double)speed keepsPitch:(NSNumber *)keepsPitch;

/* One volume for the whole clip, which is heard. Keyframes would win over
 * it and go. */
- (void)playAtVolume:(double)volume;

/* Clockwise; stays between 0 and 360 degrees. */
- (void)rotateBy:(double)degrees;

/* The time of the film at which the clip shows a moment of its media, also
 * for one that lies outside of what the clip shows now: where the end would
 * be when the clip is trimmed to there. */
- (double)boundaryForSourceTime:(double)time;

/* The part of the clip's own picture, in parts of it from its top left, is
 * made unrecognizable. */
- (void)hidePartOfPicture:(NSRect)part;

@end
