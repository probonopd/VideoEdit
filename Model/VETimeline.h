/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETrack.h"
#import "VETransitionModel.h"
#import "VETimelineMarker.h"

/* Multi-track model (SPEC 11): starts with four tracks - overlay above the
 * storyline, the primary main line, background music and titles. The fixed
 * order is part of the layout contract used by the timeline view. Additional
 * tracks can be added via addTrackOfKind:mediaType:. */
@interface VETimeline : NSObject <NSCopying>

@property (nonatomic, readonly, copy) NSArray<VETrack *> *tracks;
@property (nonatomic, readonly, strong) VETrack *mainTrack;
@property (nonatomic, readonly, strong) NSMutableArray<VETimelineMarker *> *markers;

/* Returns the first track with the given kind, or nil. */
- (VETrack *)trackForKind:(VETrackKind)kind;

/* Adds a new track and returns it. The timeline owns the track. */
- (VETrack *)addTrackOfKind:(VETrackKind)kind
                  mediaType:(VETrackMediaType)mediaType;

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
