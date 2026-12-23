/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimelineCommand.h"

/* Takes parts out of a clip of the storyline in which nothing happens, or
 * lets them pass quickly, together with the sounds that were recorded with
 * it. What comes later on any track moves up, so that everything stays with
 * the picture it belongs to. */
@interface VEShortenWaitingCommand : VETimelineCommand

/* The ranges are pairs of seconds of the film, in order and apart from each
 * other. With a speed of 0 they are cut, or else played that many times as
 * fast and silent. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                        soundIDs:(NSArray<NSString *> *)soundIDs
                          ranges:(NSArray<NSArray<NSNumber *> *> *)ranges
                           speed:(double)speed;

/* How long the sound takes to go away before each cut and to come back
 * after it, so that nothing is cut off hard. 0, the default, for no fade. */
@property (nonatomic, assign) double soundFade;

@end
