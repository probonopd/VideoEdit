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

@interface VETrack : NSObject <NSCopying>

@property (nonatomic, assign) VETrackKind kind;

/* Sorted ascending by timelineStart. */
@property (nonatomic, readonly, copy) NSArray<VEClip *> *clips;

/* Inserts keeping start-time order (stable for equal starts). */
- (void)addClip:(VEClip *)clip;
- (void)removeClip:(VEClip *)clip;
- (void)removeAllClips;

- (NSArray<VEClip *> *)clipsInTimeRange:(VETimeRange *)range;
- (double)lastClipEnd;

+ (instancetype)trackWithSerializedRepresentation:(NSDictionary *)dict;
- (NSDictionary *)serializedRepresentation;

@end
