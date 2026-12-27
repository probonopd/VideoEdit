/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEClip.h"
#import "VETimeRange.h"

/* Tracks hold clips ordered by start time; gaps are just space between
 * clip positions, never stored state. */
typedef NS_ENUM(NSInteger, VETrackKind)
{
  VETrackKindOverlay = 0,
  VETrackKindMain = 1,
  VETrackKindMusic = 2,
  VETrackKindTitles = 3
};

/* Whether a track carries video or audio content (SPEC 11). */
typedef NS_ENUM(NSInteger, VETrackMediaType)
{
  VETrackMediaTypeVideo = 0,
  VETrackMediaTypeAudio = 1
};

@interface VETrack : NSObject <NSCopying>

/* Several tracks can share a kind, so commands and the timeline view refer
 * to a track by this identity; it survives copies and save/load. */
@property (nonatomic, copy) NSString *uniqueID;
@property (nonatomic, assign) VETrackKind kind;
@property (nonatomic, assign) VETrackMediaType mediaType;
@property (nonatomic, assign) BOOL muted;
/* Leaves the pictures and titles of the track out of the film; its sound is
 * a matter of muted. */
@property (nonatomic, assign) BOOL hidden;

/* What the track does to the sound of the clips on it: a factor, and
 * where it sits between the speakers (-1 left, 0 middle, 1 right). */
@property (nonatomic, assign) double gain;
@property (nonatomic, assign) double pan;
@property (nonatomic, assign) BOOL soloed;
@property (nonatomic, assign) CGFloat height;

/* Zero-based index within the timeline's track list; set by VETimeline. */
@property (nonatomic, assign) NSInteger trackIndex;

/* Convenience: YES for VETrackKindOverlay. */
@property (nonatomic, readonly) BOOL isOverlayTrack;

/* Returns user-set height or default based on track kind (main: 60, others: 46).
 * A height of 0 means use the default. */
@property (nonatomic, readonly) CGFloat effectiveHeight;

/* Sorted ascending by timelineStart. */
@property (nonatomic, readonly, copy) NSArray<VEClip *> *clips;

/* Inserts keeping start-time order (stable for equal starts). */
- (void)addClip:(VEClip *)clip;
- (void)removeClip:(VEClip *)clip;
- (void)removeAllClips;

/* The clip with that identifier, nil when it is not on this track. Found
 * without walking through the clips. */
- (VEClip *)clipWithID:(NSString *)clipID;

- (NSArray<VEClip *> *)clipsInTimeRange:(VETimeRange *)range;
- (double)lastClipEnd;

+ (instancetype)trackWithSerializedRepresentation:(NSDictionary *)dict;
- (NSDictionary *)serializedRepresentation;

@end
