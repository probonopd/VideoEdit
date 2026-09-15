/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETrack.h"
#import "VETransitionModel.h"
#import "VETimelineMarker.h"

/* Multi-track model (SPEC 11): starts with one track of each kind - overlay
 * above the storyline, the primary main line, background music and titles.
 * More overlay, music and title tracks can be added; -tracks keeps creation
 * order while -tracksInDisplayOrder is what the view and engine lay out. */
@interface VETimeline : NSObject <NSCopying>

/* Creation order; each track's trackIndex is its position here. */
@property (nonatomic, readonly, copy) NSArray<VETrack *> *tracks;
@property (nonatomic, readonly, strong) VETrack *mainTrack;
@property (nonatomic, readonly, strong) NSMutableArray<VETimelineMarker *> *markers;

/* Returns the first track with the given kind, or nil. */
- (VETrack *)trackForKind:(VETrackKind)kind;

/* Returns the track with the given uniqueID, or nil. */
- (VETrack *)trackWithID:(NSString *)trackID;

/* Top to bottom: overlays with the newest on top (they composite like
 * layers), then the storyline, music tracks and title tracks in creation
 * order. */
- (NSArray<VETrack *> *)tracksInDisplayOrder;

/* Short row name: V1 is the storyline and overlays count up from it
 * (V2, V3, ...); music tracks are A1, A2, ...; title tracks T1, T2, ...
 * Raises NSInvalidArgumentException for a track not in this timeline. */
- (NSString *)nameForTrack:(VETrack *)track;

/* Adds a new track and returns it. The timeline owns the track. */
- (VETrack *)addTrackOfKind:(VETrackKind)kind
                  mediaType:(VETrackMediaType)mediaType;

/* Appends an existing track object, so redo brings back the very track
 * that later commands refer to. */
- (void)addTrack:(VETrack *)track;

/* Puts an existing track at a position in -tracks, so undoing a removal
 * restores the old row order. */
- (void)insertTrack:(VETrack *)track atIndex:(NSUInteger)index;

/* Never the storyline and never the last track of a kind: the storyline
 * primitives and kind-based placement rely on one track of each kind. */
- (BOOL)canRemoveTrack:(VETrack *)track;

/* Removes a track by object; does nothing if the track is not in the
 * timeline. Used by undo of VEAddTrackCommand. */
- (void)removeTrack:(VETrack *)track;

/* --- primary storyline primitives (SPEC 10) --- */

/* Places clips back to back after the current end of the main track. */
- (void)appendClipsToMain:(NSArray<VEClip *> *)clips;

/* Ripple insert at a timeline position: clips starting at or after that
 * position shift right by the inserted duration. A position falling
 * strictly inside a clip snaps to that clip's end so the storyline never
 * develops overlaps. */
- (void)insertClipsIntoMain:(NSArray<VEClip *> *)clips
                    atTime:(double)time;

/* Removes the clips with the given IDs from the main track and closes the
 * gap by sliding later material left. Fails (NO) when any ID is unknown or
 * belongs to another track. */
- (BOOL)removeClipsClosingGap:(NSArray<NSString *> *)clipIDs;

/* Splits the clip at a timeline position; returns the ID of the new right
 * half or nil when the cut point is invalid. Speed-aware: source in/out of
 * both halves map through the clip's playback rate. */
- (NSString *)splitClipWithID:(NSString *)clipID
                       atTime:(double)time;

/* --- free positioning on secondary tracks --- */

/* Overlay/Music/Titles only; the primary storyline is managed exclusively
 * by the primitives above so it can never develop accidental gaps. Moves
 * between secondary tracks are allowed. */
- (BOOL)moveClipWithID:(NSString *)clipID
                toTime:(double)time
               inTrack:(VETrackKind)destKind;

/* Same as above onto one specific track; NO when either the clip or the
 * destination is on the storyline, or the track is not in this timeline. */
- (BOOL)moveClipWithID:(NSString *)clipID
                toTime:(double)time
               toTrack:(VETrack *)destination;

/* Removes a clip without touching neighbours (secondary tracks, or forced
 * asset removal). */
- (BOOL)dropClipWithID:(NSString *)clipID;

/* --- queries --- */

- (void)addTransition:(VETransitionModel *)transition
               toClip:(NSString *)clipID
           atBoundary:(VETransitionEdge)edge;

- (NSArray<VEClip *> *)clipsInTimeRange:(VETimeRange *)range
                           acrossTracks:(BOOL)acrossTracks;
- (VEClip *)clipWithID:(NSString *)clipID;
- (NSArray<VEClip *> *)allClips;
- (double)totalDuration;

/* --- markers --- */

- (void)addMarker:(VETimelineMarker *)marker;
- (void)removeMarkerAtTime:(double)time;
- (VETimelineMarker *)markerAtTime:(double)time;
- (VETimelineMarker *)markerWithID:(NSString *)markerID;

+ (instancetype)timelineWithSerializedRepresentation:(NSDictionary *)dict;
- (NSDictionary *)serializedRepresentation;

@end
