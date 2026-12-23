/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

#import "VETransitionModel.h"

@class VEClip;
@class VECommand;
@class VEEffect;
@class VEProject;

/* Edits that take several commands, for clips and times that are given
 * rather than selected. They answer a command that is not carried out yet,
 * or nil and an error that says what is in the way. Nothing is changed. */
@interface VEFilmEdits : NSObject

/* The same change to several clips, as one step. */
+ (VECommand *)commandToChangeClips:(NSArray<VEClip *> *)clips
                          inProject:(VEProject *)project
                               name:(NSString *)name
                           mutation:(void (^)(VEClip *clip))mutation;

/* Another speed for clips, and for the sounds that were recorded with them,
 * as far as those lie within their clip (see -[VEProject
 * soundsRecordedWithClip:]). */
+ (VECommand *)commandToPlayClips:(NSArray<VEClip *> *)clips
                          atSpeed:(double)speed
                       keepsPitch:(NSNumber *)keepsPitch
                        inProject:(VEProject *)project
                             name:(NSString *)name;
/* Those sounds that go along, or those that cannot because they last longer
 * than the clip; without the clips themselves. */
+ (NSArray<VEClip *> *)soundsOfClips:(NSArray<VEClip *> *)clips
                       thatPlayAlong:(BOOL)along
                           inProject:(VEProject *)project;

/* Cuts ranges out of a clip on a sound track, such as a voice, and with it
 * out of all tracks, so that everything stays with the words it was put to:
 * pictures, titles, subtitles and music are cut there too, and what comes
 * later moves up. The sound of each clip that is cut fades for soundFade
 * seconds on both sides. */
+ (VECommand *)commandToCutRanges:(NSArray<NSArray<NSNumber *> *> *)ranges
                          ofSound:(VEClip *)clip
                        soundFade:(double)fade
                        inProject:(VEProject *)project
                            error:(NSError **)error;

/* Puts clips into the storyline at exactly a time, cutting the clip that
 * plays there in two. At a cut, or in a transition, nothing is cut. */
+ (VECommand *)commandToInsertClips:(NSArray<VEClip *> *)clips
                             atTime:(double)time
                          inProject:(VEProject *)project
                               name:(NSString *)name
                              error:(NSError **)error;

/* Holds the picture that the storyline shows at a time for some seconds;
 * what comes later moves. The still is the clip to be inserted. */
+ (VECommand *)commandToFreezeAtTime:(double)time
                             seconds:(double)seconds
                           inProject:(VEProject *)project
                               still:(VEClip **)still
                               error:(NSError **)error;

/* The border belongs to transitions that move the picture; a negative width
 * leaves the one that the transition brings. */
+ (VECommand *)commandToAddTransition:(NSString *)transitionID
                              seconds:(double)seconds
                          borderWidth:(double)width
                          borderColor:(NSString *)colorHex
                               toEdge:(VETransitionEdge)edge
                               ofClip:(VEClip *)clip
                            inProject:(VEProject *)project;

/* The longest that a transition at this edge can be: half of the shorter
 * clip when it overlaps two of them, else half of this one. */
+ (double)longestTransition:(NSString *)transitionID
                     atEdge:(VETransitionEdge)edge
                     ofClip:(VEClip *)clip
                  inProject:(VEProject *)project;

/* Ranges without a part at their beginning and at their end; those that have
 * nothing left are gone. Pairs of seconds. */
+ (NSArray<NSArray<NSNumber *> *> *)
    ranges:(NSArray<NSArray<NSNumber *> *> *)ranges
    leavingAtStart:(double)start atEnd:(double)end;

/* Cuts ranges out of a clip of the storyline, together with the sounds that
 * were recorded with it, or plays them faster when the speed is not 0. */
+ (VECommand *)commandToShortenRanges:(NSArray<NSArray<NSNumber *> *> *)ranges
                               ofClip:(VEClip *)clip
                                speed:(double)speed
                            soundFade:(double)fade
                            inProject:(VEProject *)project
                                error:(NSError **)error;

/* Makes an area of the frame, as seen at the first of the times, unreadable.
 * Between the two times only when they are not those of the clip, which is
 * then cut there. */
+ (VECommand *)commandToHideArea:(NSRect)area
                          ofClip:(VEClip *)clip
                            from:(double)from
                              to:(double)to
                       inProject:(VEProject *)project
                           error:(NSError **)error;

/* A mosaic over a part of a clip's own picture, in parts of it from its top
 * left. */
+ (VEEffect *)effectHidingPartOfPicture:(NSRect)part;

@end
