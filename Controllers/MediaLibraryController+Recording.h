/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MediaLibraryController.h"

@class VERecording;

@interface MediaLibraryController (Recording)

/* A recording that just ended: into the library and into the film at this
 * time, or at the end when the playhead stands there, as one step. The
 * voice and the computer's sound go on sound tracks of their own, exactly
 * under the picture. In a film without any clip the project takes over the
 * size and the frame rate of the recording. */
- (void)importRecording:(VERecording *)recording atTime:(double)time;

@end
