/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimelineCommand.h"

@class VEClip;

/* Puts captions for a clip that is in the film already on a track of
 * titles that holds nothing else. */
@interface VEAddCaptionsCommand : VETimelineCommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                        captions:(NSArray<VEClip *> *)captions;

@end

/* Puts a recording into the film: the picture into the storyline, cutting
 * the clip under the given time in two when it is inside the film, each
 * sound on a sound track where it is free, and captions on a track of
 * titles that holds nothing else. Everything begins with the picture. */
@interface VEAddRecordingCommand : VEAddCaptionsCommand

/* The picture may be nil; the sounds then begin at the time. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                         picture:(VEClip *)picture
                          sounds:(NSArray<VEClip *> *)sounds
                        captions:(NSArray<VEClip *> *)captions
                          atTime:(double)time;

@end
