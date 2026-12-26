/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETrack.h"
#import "VETransitionModel.h"
#import "VETimelineMarker.h"

@class VESubtitle;

/* The film that a timeline is part of, as far as edits have to know it. */
@protocol VETimelineOwner
/* The seconds of a clip's media; 0 for what can last for any time. */
- (double)mediaLengthOfClip:(VEClip *)clip;
/* They keep to their pictures like the markers. */
- (NSArray<VESubtitle *> *)subtitles;
- (void)setSubtitles:(NSArray<VESubtitle *> *)subtitles;
@end

/* Multi-track model (SPEC 11): starts with one track of each kind - overlay
 * above the storyline, the primary main line, background music and titles.
 * More overlay, music and title tracks can be added; -tracks keeps creation
 * order while -tracksInDisplayOrder is what the view and engine lay out. */
@interface VETimeline : NSObject <NSCopying>

/* The project that the timeline is part of, which sets it. */
@property (nonatomic, assign) id<VETimelineOwner> owner;
/* 0 as well for a timeline that is part of no project. */
- (double)mediaLengthOfClip:(VEClip *)clip;

/* Creation order; each track's trackIndex is its position here. */
@property (nonatomic, readonly, copy) NSArray<VETrack *> *tracks;
@property (nonatomic, readonly, strong) VETrack *mainTrack;
@property (nonatomic, readonly, strong) NSMutableArray<VETimelineMarker *> *markers;

/* Returns the first track with the given kind, or nil. */
- (VETrack *)trackForKind:(VETrackKind)kind;

/* Returns the track with the given uniqueID, or nil. */
- (VETrack *)trackWithID:(NSString *)trackID;

/* Top to bottom as the picture is stacked, so that what covers something
 * stands above it: title tracks, then overlays, the newest of each on top.
 * Below them the storyline and the music tracks in creation order. */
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

/* Ripple insert at a timeline position: the clips go in before the first
 * clip starting at or after that position, and everything after them
 * moves right. A position strictly inside a clip means after that clip, so
 * an insert never splits a clip or lands inside a transition overlap. */
- (void)insertClipsIntoMain:(NSArray<VEClip *> *)clips
                    atTime:(double)time;

/* The cut of the storyline nearest to a time, for putting something there by
 * hand: past the middle of a clip means after it. Clips that are moved are
 * left out, as if the storyline had closed up behind them; nil when what is
 * put there is new. */
- (NSUInteger)storylineIndexNearestTime:(double)time
                           withoutClips:(NSArray<VEClip *> *)moved;

/* The same for clips dragged by one of them, whose start is at time. */
- (NSUInteger)storylineIndexForClips:(NSArray<VEClip *> *)moved
                              heldBy:(VEClip *)held
                              atTime:(double)time;

/* Where that cut is on the storyline as it is now. */
- (double)timeOfStorylineIndex:(NSUInteger)index
                  withoutClips:(NSArray<VEClip *> *)moved;

- (void)insertClipsIntoMain:(NSArray<VEClip *> *)clips
                    atIndex:(NSUInteger)index;

/* Inserts right after a storyline clip; a time would be ambiguous where a
 * dissolve overlaps two clips. Does nothing for clips off the storyline. */
- (void)insertClipsIntoMain:(NSArray<VEClip *> *)clips
                  afterClip:(VEClip *)clip;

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

/* --- transitions on the storyline (SPEC 16) --- */

/* A transition between two storyline clips is stored on the left clip's
 * outgoing slot. Dissolves and wipes overlap the two clips by their
 * duration, limited to half of the shorter clip; the storyline gets
 * shorter accordingly. Dips to black or white do not overlap. */

/* Re-lays out the storyline after its clips or their transitions changed:
 * from zero, without gaps, each clip starting where the previous one ends
 * minus their overlap. */
- (void)packMainTrack;

/* The storyline clip right before a clip, or nil for the first clip and
 * for clips on other tracks. */
- (VEClip *)clipBefore:(VEClip *)clip;

/* The transition into a clip: the previous storyline clip's outgoing
 * transition, or the clip's own incoming one when nothing precedes it. */
- (VETransitionModel *)transitionBeforeClip:(VEClip *)clip;

/* How far the next storyline clip overlaps this one, in seconds. */
- (double)overlapAfterClip:(VEClip *)clip;

/* How many seconds the transition at an edge of a clip plays; 0 for a cut.
 * It gets shorter with its clips and becomes longer again with them, so this
 * can be less than what it was set to. */
- (double)playedLengthOfTransitionAtEdge:(VETransitionEdge)edge
                                  ofClip:(VEClip *)clip;

/* What to tell the user when it plays shorter than it was set to; nil when
 * it does not. */
- (NSString *)noteOnTransitionAtEdge:(VETransitionEdge)edge
                              ofClip:(VEClip *)clip;

/* --- queries --- */

- (NSArray<VEClip *> *)clipsInTimeRange:(VETimeRange *)range
                           acrossTracks:(BOOL)acrossTracks;
- (VEClip *)clipWithID:(NSString *)clipID;

/* The track a clip sits on, or nil when no track has it. */
- (VETrack *)trackContainingClipID:(NSString *)clipID;
- (NSArray<VEClip *> *)allClips;
- (double)totalDuration;

/* --- markers --- */

- (void)addMarker:(VETimelineMarker *)marker;
- (void)removeMarkerAtTime:(double)time;
- (VETimelineMarker *)markerAtTime:(double)time;
- (VETimelineMarker *)markerWithID:(NSString *)markerID;
- (void)removeMarkerWithID:(NSString *)markerID;

/* For drawing and for jumping from marker to marker. */
- (NSArray<VETimelineMarker *> *)markersInTimeOrder;
- (VETimelineMarker *)markerAfterTime:(double)time;
- (VETimelineMarker *)markerBeforeTime:(double)time;

+ (instancetype)timelineWithSerializedRepresentation:(NSDictionary *)dict;
- (NSDictionary *)serializedRepresentation;

@end
