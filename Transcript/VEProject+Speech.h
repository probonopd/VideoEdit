/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProject.h"

@class VETranscriptItem;

/* What a project knows about the words that are said in its film. */
@interface VEProject (Speech)

/* The clips whose sound is in the film, in the order of the tracks: not
 * muted, not on a track that is, and not beside one that plays solo. */
- (NSArray<VEClip *> *)clipsHeard;

/* The corrections with one more. A text of nil takes back the correction of
 * this word, an empty one takes the word out of the transcript. For
 * VESetProjectValueCommand with the key path "spokenCorrections". */
- (NSDictionary *)correctionsWithText:(NSString *)text
                              forItem:(VETranscriptItem *)item;

/* The words that the user wrote into this film, for the recognizer to
 * expect. Without doubles. */
- (NSArray<NSString *> *)correctedWords;

@end
