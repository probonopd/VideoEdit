/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VECommandStack.h"
#import "VETimelineCommand.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VEEffect.h"

@class VETimeMap;

/* Which edge of a clip a trim command moves (SPEC 12). */
typedef NS_ENUM(NSInteger, VETrimEdge)
{
  VETrimEdgeLeft = 0,
  VETrimEdgeRight = 1
};

/* Which boundary slot of a clip hosts a transition (SPEC 16). VETransitionEdge
 * is defined in VETransitionModel.h, which VETimeline.h already imports. */

/* What a clip that became longer or shorter does to the others, shared by
 * the commands that change a clip's speed or source range. On the
 * storyline the clips behind it move along, and with them whatever lies on
 * the other tracks from there on, as after a trim: a title stays over its
 * picture. On another track the clips behind it only make room when it
 * would run into them. The places from before are kept for undo. */
@interface VELengthChange : NSObject

/* Create it before the clip changes. */
- (instancetype)initWithTimeline:(VETimeline *)timeline clip:(VEClip *)clip;

/* Call after the clip changed; does nothing when it kept its length. */
- (void)moveFollowingClips;

/* Whether the clip got another length. */
- (BOOL)hasMovedClips;

/* Puts every clip back where it was; call after the clip was restored. */
- (void)restore;

@end

/* Posted with the timeline when clips had to begin later than their picture
 * would have them: userInfo has the seconds by the id of the clip. */
extern NSString * const VEClipsGaveWayNotification;

/* Clips of the other tracks move along with the storyline. Those that lay
 * one behind the other do so afterwards as well: where the picture became
 * too short for both, the later one begins when the other ends. Clips that
 * lay over each other before were put there on purpose and stay together. */
@interface VEClipRoom : NSObject

/* Create it before the clips move. */
- (instancetype)initWithTimeline:(VETimeline *)timeline;

/* Call after they moved. Clips that were taken somewhere by hand stay
 * exactly there. */
- (void)makeRoomExceptForClips:(NSArray<VEClip *> *)moved;

@end

/* Titles, overlays and sounds belong to the picture they were placed over:
 * each keeps to the moment of the picture that it began with. When that is
 * taken out, it begins at the cut and keeps its length. Two stay where they
 * are: what begins with the film and lies under several pictures, such as
 * music, and what lies under several pictures of which the first is taken
 * elsewhere. The clips make room for one another as VEClipRoom says. */
@interface VEPictureTies : NSObject

/* Create it before the storyline changes. */
- (instancetype)initWithTimeline:(VETimeline *)timeline;

/* The storyline from before. */
- (VETimeMap *)map;

/* Call after it changed. The clips in moved were taken somewhere by hand. */
- (void)followStorylineWithMovedClips:(NSArray<VEClip *> *)moved;

@end

/* Several commands as one step on the stack, so one thing the user did
 * is one thing to undo. Executing stops and rolls back when a part
 * fails, so the group is all or nothing. */
@interface VEGroupCommand : VECommand

- (instancetype)initWithName:(NSString *)name
                    commands:(NSArray<VECommand *> *)commands;

@end

/* Adds clips to the timeline. On the main track the clips join the
 * magnetic storyline (append, or ripple insert at a time); on secondary
 * tracks they are free-placed. Undo removes them again with gap closing
 * on main. */
@interface VEAddClipsCommand : VETimelineCommand

/* Appends to the end of the primary storyline. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips;

/* Ripple-inserts into the primary storyline at a timeline position. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips
                    insertAtTime:(double)time;

/* Places on the first secondary track (never Main) of a kind at a fixed
 * time. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips
                         onTrack:(VETrackKind)kind
                          atTime:(double)time;

/* Places on one specific secondary track (never Main) at a fixed time. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                           clips:(NSArray<VEClip *> *)clips
                   onTrackWithID:(NSString *)trackID
                          atTime:(double)time;

@end

/* Removes clips by ID. Main-track removals close their gap; undo puts
 * the exact clips (deep copies keep effects/keyframes/transitions and
 * positions) back where they were. */
@interface VERemoveClipsCommand : VETimelineCommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                         clipIDs:(NSArray<NSString *> *)clipIDs;

@end

/* Moves one clip to another track kind and start time. Moves along or
 * out of the main storyline run through remove+insert so the primary
 * line stays magnetic (SPEC 10/13); secondary-to-secondary moves are
 * free placements. */
@interface VEMoveClipCommand : VETimelineCommand

/* Moves onto the first track of a kind. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                    toTrackKind:(VETrackKind)destKind
                          atTime:(double)newStart;

/* Moves onto one specific track; undo returns the clip to the exact track
 * it came from. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                   toTrackWithID:(NSString *)trackID
                          atTime:(double)newStart;

/* Other clips that were selected and go along: on the storyline they stay
 * together with the clip in their order, elsewhere they move on their own
 * tracks by the same time. */
@property (nonatomic, copy) NSArray<NSString *> *companionIDs;

/* For a move to the storyline: which place the clip gets there, counted
 * from 0 without the clips that move. NSNotFound, the default, looks for the
 * cut nearest to the time, as for a clip dropped by hand. */
@property (nonatomic, assign) NSUInteger storylineIndex;

@end

/* Trims one edge of a clip to a boundary time. Left trims advance the
 * source in-point; right trims move the source out-point. On the main
 * storyline neighbours ripple so no gap or overlap can appear. */
@interface VETrimClipCommand : VETimelineCommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                            edge:(VETrimEdge)edge
                 toBoundaryTime:(double)time;

@end

/* Splits a clip at a timeline position (SPEC 12). Undo merges back to
 * the original single clip state from a saved deep copy. */
@interface VESplitClipCommand : VETimelineCommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                          atTime:(double)time;

/* The clip that holds the part after the split, once executed. */
- (NSString *)rightClipID;

@end

/* Duplicates clips: on main directly after each original (magnetic),
 * on secondary tracks offset on the same track. Duplicates get fresh
 * IDs; undo removes only the duplicates. */
@interface VEDuplicateClipsCommand : VETimelineCommand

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

/* YES when the value changes the clip's length, so the storyline has to be
 * laid out again. Default: NO. */
- (BOOL)changesDuration;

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

/* Attaches a transition to the incoming or outgoing edge of a clip. On
 * the storyline a transition into a clip that has a predecessor lands on
 * that predecessor's outgoing slot, so each boundary has one transition;
 * dissolves and wipes then overlap the two clips. VETransitionCut clears
 * the slot. An occupied slot is replaced and restored by undo. */
@interface VEAddTransitionCommand : VETimelineCommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                            edge:(VETransitionEdge)edge
                  transitionType:(NSString *)transitionType
                 durationSeconds:(double)durationSeconds;

@end

/* Detaches the transition from one edge of a clip, resolving the edge the
 * same way as VEAddTransitionCommand; undo restores it exactly. */
@interface VERemoveTransitionCommand : VETimelineCommand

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

/* Removes a track together with its clips (SPEC 11). Only tracks the
 * timeline allows to go (-canRemoveTrack:) are valid. Undo puts the very
 * same track back at its old position, so later commands still find it. */
@interface VERemoveTrackCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                         trackID:(NSString *)trackID;

@end

/* Removes a clip and ripples subsequent clips to close the gap on the
 * main storyline. */
@interface VERippleDeleteCommand : VETimelineCommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID;

@end

/* Markers on the timeline ruler (SPEC 9). Each command changes one marker
 * so that undo puts back exactly what was there before. */
@interface VEAddMarkerCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                            time:(double)time
                           label:(NSString *)label;

/* The marker it added, for selecting or renaming it right away. */
- (NSString *)markerID;

@end

@interface VERemoveMarkerCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                        markerID:(NSString *)markerID;

@end

@interface VERenameMarkerCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                        markerID:(NSString *)markerID
                           label:(NSString *)label;

@end

@interface VEMoveMarkerCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                        markerID:(NSString *)markerID
                          toTime:(double)time;

@end

/* Where an overlay clip sits, how large it is and how far it is turned
 * (SPEC 23). The engine reads these as the keyframe value at the start of
 * the clip, so that is where they are kept. */
typedef NS_ENUM(NSInteger, VEClipGeometryParameter)
{
  VEClipGeometryPositionX = 0,
  VEClipGeometryPositionY = 1,
  VEClipGeometryScale = 2,
  VEClipGeometryRotation = 3
};

@interface VESetClipGeometryCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                       parameter:(VEClipGeometryParameter)parameter
                           value:(double)value;

@end
