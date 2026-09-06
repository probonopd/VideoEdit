/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VECommandStack.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VEEffect.h"

/* Which edge of a clip a trim command moves (SPEC 12). */
typedef NS_ENUM(NSInteger, VETrimEdge)
{
  VETrimEdgeLeft = 0,
  VETrimEdgeRight = 1
};

/* Which boundary slot of a clip hosts a transition (SPEC 16). VETransitionEdge
 * is defined in VETransitionModel.h, which VETimeline.h already imports. */

/* Adds clips to the timeline. On the main track the clips join the
 * magnetic storyline (append, or ripple insert at a time); on secondary
 * tracks they are free-placed. Undo removes them again with gap closing
 * on main. */
@interface VEAddClipsCommand : VECommand

/* Appends to the end of the primary storyline. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips;

/* Ripple-inserts into the primary storyline at a timeline position. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips
                    insertAtTime:(double)time;

/* Places on one secondary track (never Main) at a fixed time. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips
                         onTrack:(VETrackKind)kind
                          atTime:(double)time;

@end

/* Removes clips by ID. Main-track removals close their gap; undo puts
 * the exact clips (deep copies keep effects/keyframes/transitions and
 * positions) back where they were. */
@interface VERemoveClipsCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                         clipIDs:(NSArray<NSString *> *)clipIDs;

@end

/* Moves one clip to another track kind and start time. Moves along or
 * out of the main storyline run through remove+insert so the primary
 * line stays magnetic (SPEC 10/13); secondary-to-secondary moves are
 * free placements. */
@interface VEMoveClipCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                    toTrackKind:(VETrackKind)destKind
                          atTime:(double)newStart;

@end

/* Trims one edge of a clip to a boundary time. Left trims advance the
 * source in-point; right trims move the source out-point. On the main
 * storyline neighbours ripple so no gap or overlap can appear. */
@interface VETrimClipCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                            edge:(VETrimEdge)edge
                 toBoundaryTime:(double)time;

@end

/* Splits a clip at a timeline position (SPEC 12). Undo merges back to
 * the original single clip state from a saved deep copy. */
@interface VESplitClipCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                          atTime:(double)time;

@end

/* Duplicates clips: on main directly after each original (magnetic),
 * on secondary tracks offset on the same track. Duplicates get fresh
 * IDs; undo removes only the duplicates. */
@interface VEDuplicateClipsCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                         clipIDs:(NSArray<NSString *> *)clipIDs;

@end

/* Sets one numeric parameter of one effect instance on a clip.
 * Consecutive edits of the same clip/effect/parameter coalesce into a
 * single undo step that always restores the oldest value. */
@interface VESetEffectParameterCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                     effectIndex:(NSUInteger)index
                  parameterNamed:(NSString *)paramName
                           value:(double)value;

@end

/* Shared machinery for single-double clip properties (volume, opacity,
 * speed): captures the old value once per command so a coalesced series
 * always restores the value from before the first edit, and coalesces
 * consecutive edits of the same clip into one undo step. Subclasses
 * define the accepted range and where the value lands. */
@interface VEClipScalarCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                           value:(double)value
                            name:(NSString *)name;

/* Range check applied before any mutation. */
- (BOOL)acceptsValue:(double)value;

/* Writes the value onto the clip's matching property. */
- (void)applyValue:(double)value toClip:(VEClip *)clip;

@end

@interface VESetVolumeCommand : VEClipScalarCommand
- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                           value:(double)value;
@end

@interface VESetOpacityCommand : VEClipScalarCommand
- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                           value:(double)value;
@end

@interface VESetSpeedCommand : VEClipScalarCommand
- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                           value:(double)value;
@end

/* Attaches a transition model to the incoming or outgoing slot of a
 * clip. An occupied slot is replaced and its previous content restored
 * by undo. */
@interface VEAddTransitionCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                            edge:(VETransitionEdge)edge
                  transitionType:(NSString *)transitionType
                 durationSeconds:(double)durationSeconds;

@end

/* Detaches the transition from one slot; undo restores it exactly. */
@interface VERemoveTransitionCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                            edge:(VETransitionEdge)edge;

@end

/* Merges keys into a title clip's payload dictionary; undo restores the
 * whole previous payload. */
@interface VESetTitleTextCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
               titlePayloadMerge:(NSDictionary<NSString *, id> *)merge;

@end

/* Adds a new track of the given kind and media type to the timeline
 * (SPEC 11). Undo removes the track. */
@interface VEAddTrackCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                             kind:(VETrackKind)kind
                        mediaType:(VETrackMediaType)mediaType;

@end

/* Removes a clip and ripples subsequent clips to close the gap on the
 * main storyline. */
@interface VERippleDeleteCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID;

@end
