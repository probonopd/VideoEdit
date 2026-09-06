/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEEffect.h"
#import "VEKeyframes.h"
#import "VETransitionModel.h"

/* Keys inside the titlePayload dictionary (SPEC 15). Colors are hex
 * strings so the model layer never needs AppKit color types. */
extern NSString * const VETitleTextKey;
extern NSString * const VETitleFontNameKey;
extern NSString * const VETitleFontSizeKey;
extern NSString * const VETitleColorHexKey;
extern NSString * const VETitleBackgroundColorHexKey;
extern NSString * const VETitleAlignmentKey;
extern NSString * const VETitleFadeInSecondsKey;
extern NSString * const VETitleFadeOutSecondsKey;

/* One clip on one track. assetID == nil means a title clip whose content
 * lives in titlePayload. For images/titles sourceIn/sourceOut encode the
 * display duration since there is no source timeline to trim. */
@interface VEClip : NSObject <NSCopying>

@property (nonatomic, copy) NSString *uniqueID;
@property (nonatomic, copy) NSString *assetID;
@property (nonatomic, copy) NSDictionary *titlePayload;

/* Position on its track in project seconds. */
@property (nonatomic, assign) double timelineStart;

/* Source range in media seconds; for titles/images: 0..duration. */
@property (nonatomic, assign) double sourceIn;
@property (nonatomic, assign) double sourceOut;

/* Playback rate: >1 fast, <1 slow. */
@property (nonatomic, assign) double speed;

@property (nonatomic, assign) double volume;
@property (nonatomic, assign) BOOL muted;
@property (nonatomic, assign) double opacity;
@property (nonatomic, assign) double fadeInSeconds;
@property (nonatomic, assign) double fadeOutSeconds;

@property (nonatomic, readonly, strong) NSMutableArray<VEEffect *> *effects;
@property (nonatomic, strong) VETransitionModel *transitionIn;
@property (nonatomic, strong) VETransitionModel *transitionOut;

/* Keyframe tracks; empty means "use the constant property". */
@property (nonatomic, readonly, strong) VEKeyframes *volumeKeyframes;
@property (nonatomic, readonly, strong) VEKeyframes *opacityKeyframes;
@property (nonatomic, readonly, strong) VEKeyframes *positionXKeyframes;
@property (nonatomic, readonly, strong) VEKeyframes *positionYKeyframes;
@property (nonatomic, readonly, strong) VEKeyframes *scaleKeyframes;
@property (nonatomic, readonly, strong) VEKeyframes *rotationKeyframes;

+ (instancetype)clipWithAssetID:(NSString *)assetID;
+ (instancetype)titleClipWithText:(NSString *)text
                  durationSeconds:(double)durationSeconds;
+ (instancetype)clipWithSerializedRepresentation:(NSDictionary *)dict;

/* Replaces every property of the receiver with the deserialized state so
 * an existing clip object (already referenced by tracks and commands) can
 * be rolled back without reinserting it. The unique ID is preserved. */
- (void)restoreFromSerializedRepresentation:(NSDictionary *)dict;

- (BOOL)isTitleClip;

/* (sourceOut - sourceIn). */
- (double)sourceDuration;
/* sourceDuration / speed: how long the clip occupies the timeline. */
- (double)timelineDuration;
/* Convenience: timelineStart + timelineDuration. */
- (double)timelineEnd;

/* Maps a timeline position onto the source media time. */
- (double)sourceTimeAtTimelineTime:(double)t;
/* Trims the right edge so that the clip ends at timeline position t. */
- (void)setTimelineEndTime:(double)t;

- (NSDictionary *)serializedRepresentation;

@end
