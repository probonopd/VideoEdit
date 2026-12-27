/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEEffect.h"
#import "VEKeyframes.h"
#import "VETransitionModel.h"
#import "VEAutoMotionPreset.h"
@class VEDuckingEffect;
@class VETitleTemplate;
@class VEAudioEffect;
@class VESpeedKeyframe;

/* Keys inside the titlePayload dictionary (SPEC 15). Colors are hex
 * strings so the model layer never needs AppKit color types. */
extern NSString * const VETitleTextKey;
extern NSString * const VETitleFontNameKey;
extern NSString * const VETitleFontSizeKey;
extern NSString * const VETitleColorHexKey;
extern NSString * const VETitleBackgroundColorHexKey;
extern NSString * const VETitleBackgroundAlphaKey;
extern NSString * const VETitleAlignmentKey;
/* YES draws the background as a plate with round corners behind the text
 * rather than across the frame. */
extern NSString * const VETitlePlateKey;
/* What the title was made for: VETitleRoleKeystroke for the caption of a
 * shortcut, absent for a title the user wrote. */
extern NSString * const VETitleRoleKey;
extern NSString * const VETitleRoleKeystroke;
/* An empty place on the storyline: see -isGap. */
extern NSString * const VETitleRoleGap;
/* Where the title sits in the frame, as fractions of its width and
 * height, measured from the left and from the top; the middle of the
 * text goes there. Absent means the middle of the frame, which is where
 * titles were always drawn (SPEC 15). */
extern NSString * const VETitlePositionXKey;
extern NSString * const VETitlePositionYKey;
extern NSString * const VETitleFadeInSecondsKey;
extern NSString * const VETitleFadeOutSecondsKey;
extern NSString * const VETitleAnimationDurationKey;

/* Blend modes for overlay clip compositing. Used with qtblend transition. */
typedef NS_ENUM(NSInteger, VEBlendMode) {
  VEBlendModeNormal = 0,
  VEBlendModeMultiply,
  VEBlendModeScreen,
  VEBlendModeOverlay,
  VEBlendModeSoftLight,
  VEBlendModeHardLight,
  VEBlendModeDifference,
  VEBlendModeExclusion
};

/* One clip on one track. assetID == nil means a title clip whose content
 * lives in titlePayload. For images/titles sourceIn/sourceOut encode the
 * display duration since there is no source timeline to trim. */
@interface VEClip : NSObject <NSCopying>

@property (nonatomic, copy) NSString *uniqueID;
@property (nonatomic, copy) NSString *assetID;
@property (nonatomic, copy) NSDictionary *titlePayload;

/* Whether the sound of the media is replaced by one that was cleaned,
 * leveled and limited for speech, before anything else is done to it.
 * How strongly is written in voiceSettings as VoiceEnhanceSettings writes
 * itself down; nil means its default. Switching off keeps the settings. */
@property (nonatomic, assign) BOOL enhancesVoice;
@property (nonatomic, copy) NSDictionary *voiceSettings;

/* Position on its track in project seconds. */
@property (nonatomic, assign) double timelineStart;

/* Source range in media seconds; for titles/images: 0..duration. */
@property (nonatomic, assign) double sourceIn;
@property (nonatomic, assign) double sourceOut;

/* Playback rate: >1 fast, <1 slow. */
@property (nonatomic, assign) double speed;

/* Whether sound keeps its pitch when the speed is not 1. YES by default, so
 * that voices stay voices; NO gives the sound of a tape running faster or
 * slower. */
@property (nonatomic, assign) BOOL keepsPitch;

/* Plays the clip backwards (SPEC 18). The speed stays a positive factor;
 * this only says in which direction the source is read. */
@property (nonatomic, assign, getter=isReversed) BOOL reversed;

/* Holds the picture at sourceIn for the clip's whole length (a freeze
 * frame); speed and direction do not apply. */
@property (nonatomic, assign, getter=isFrozen) BOOL frozen;

@property (nonatomic, assign) double volume;
@property (nonatomic, assign) BOOL muted;
@property (nonatomic, assign) double opacity;
@property (nonatomic, assign) double fadeInSeconds;
@property (nonatomic, assign) double fadeOutSeconds;

/* Opacity fade in/out: animates opacity at clip boundaries. */
@property (nonatomic, assign) double opacityFadeInDuration;
@property (nonatomic, assign) double opacityFadeOutDuration;

/* Flip and rotation transforms (Phase 33). Applied in addition to
 * any keyframe-based motion (positionX/Y, scale, rotation). */
@property (nonatomic, assign) BOOL flipHorizontal;
@property (nonatomic, assign) BOOL flipVertical;
@property (nonatomic, assign) double rotationDegrees;

/* Whether a picture of another shape than the film's frame fills it and is
 * cropped (YES), or is fitted into it with empty sides (NO, the default).
 * See -coversFrame. */
@property (nonatomic, assign) BOOL fillsFrame;

/* Automatic motion preset for still image clips (SPEC 22). Only meaningful
 * when the clip has no source media (title clip) or references an image
 * asset. Defaults to VEAutoMotionPresetNone. */
@property (nonatomic, assign) VEAutoMotionPreset autoMotionPreset;

/* A motion preset and the movement of a title take the clip's length, and
 * go on where they were when the clip is split: motionLength is then the
 * length they were made for, in seconds, and motionOffset how much of it
 * lies before this clip. Both are 0 for a clip that has its movement for
 * itself; choosing another preset makes it one again. */
@property (nonatomic, assign) double motionOffset;
@property (nonatomic, assign) double motionLength;

/* Gives the clip the movement it has now to share with a part of it. */
- (void)fixMotion;

@property (nonatomic, readonly, strong) NSMutableArray<VEEffect *> *effects;
@property (nonatomic, strong) VETransitionModel *transitionIn;
@property (nonatomic, strong) VETransitionModel *transitionOut;

/* Audio ducking configuration (SPEC 20). When enabled on a clip,
 * background audio clips will have their volume reduced during the
 * clip's active timeline range. Nil means no ducking configured. */
@property (nonatomic, strong) VEDuckingEffect *duckingEffect;

/* Audio effects for this clip (SPEC 19): EQ, Compressor, Reverb,
 * Noise Reduction. Stored separately from video effects. */
@property (nonatomic, readonly, strong) NSMutableArray<VEAudioEffect *> *audioEffects;

/* Keyframe tracks; empty means "use the constant property".
 * These are the canonical keyframe stores used by the engine. */
@property (nonatomic, readonly, strong) VEKeyframes *volumeKeyframes;
@property (nonatomic, readonly, strong) VEKeyframes *opacityKeyframes;
@property (nonatomic, readonly, strong) VEKeyframes *positionXKeyframes;
@property (nonatomic, readonly, strong) VEKeyframes *positionYKeyframes;
@property (nonatomic, readonly, strong) VEKeyframes *scaleKeyframes;
@property (nonatomic, readonly, strong) VEKeyframes *rotationKeyframes;

/* Every keyed property of the clip, for changes that apply to all of
 * them, such as how their values travel between keys. */
- (NSArray<VEKeyframes *> *)allKeyframeTracks;

/* The times, counted from the start of the clip and in order, at which the
 * volume, the opacity, the size or the place has a key. A size or place that
 * holds for the whole clip is kept as one key at its start; that is a
 * setting and not listed. */
- (NSArray<NSNumber *> *)keyframeTimes;

/* Takes away all of those keys that are less than a distance from a time. */
- (void)removeKeyframesNear:(double)time within:(double)distance;

/* Speed ramping keyframes (SPEC 18). When empty, clip.speed is constant.
 * When populated, speed varies over time according to the keyframes. */
@property (nonatomic, readonly, strong) NSMutableArray<VESpeedKeyframe *> *speedKeyframes;

/* Video stabilization: when YES, applies deshake filter to the clip. */
@property (nonatomic, assign) BOOL stabilizationEnabled;

/* Blend mode for overlay clip compositing (Phase 37). Enum defined above. */
@property (nonatomic, assign) VEBlendMode blendMode;

/* Audio gain multiplier (0.0-4.0, default 1.0). Boosts or reduces audio
 * level beyond normal. Applied before volume in the MLT filter chain. */
@property (nonatomic, assign) double audioGain;

/* Color label for visual categorization. Hex string
 * without "#", e.g. "FF0000" for red, or nil/empty for no label. */
@property (nonatomic, copy) NSString *colorLabelHex;

/* UI-facing keyframe animations keyed by property name ("volume", "opacity",
 * "positionX", "positionY", "scale", "rotation"). Each VEKeyframeAnimation
 * wraps the corresponding keyframe track and adds keyframe-mode state (SPEC 24). */
@property (nonatomic, readonly, strong) NSDictionary<NSString *, id> *keyframeAnimations;

+ (instancetype)clipWithAssetID:(NSString *)assetID;
+ (instancetype)titleClipWithText:(NSString *)text
                   durationSeconds:(double)durationSeconds;
+ (instancetype)titleClipWithText:(NSString *)text
                   durationSeconds:(double)durationSeconds
                       usingTemplate:(VETitleTemplate *)template;
+ (instancetype)clipWithSerializedRepresentation:(NSDictionary *)dict;

/* Replaces every property of the receiver with the deserialized state so
 * an existing clip object (already referenced by tracks and commands) can
 * be rolled back without reinserting it. The unique ID is preserved. */
- (void)restoreFromSerializedRepresentation:(NSDictionary *)dict;

- (BOOL)isTitleClip;

/* Black that keeps a place on the storyline free, which cannot be empty. It
 * is a title without a text, and becomes a title when it is given one. */
+ (instancetype)gapWithDuration:(double)seconds;
- (BOOL)isGap;

/* (sourceOut - sourceIn). */
- (double)sourceDuration;
/* sourceDuration / speed: how long the clip occupies the timeline. */
- (double)timelineDuration;
/* Convenience: timelineStart + timelineDuration. */
- (double)timelineEnd;

/* Maps a timeline position onto the source media time. */
- (double)sourceTimeAtTimelineTime:(double)t;

/* Seconds of the media that pass in a second of the film; 1 for a still. */
- (double)mediaSecondsPerSecond;
/* Trims the right edge so that the clip ends at timeline position t. */
/* How far the ends of the clip can be pulled out before the media ends,
 * which is mediaLength seconds long; 0 for a photo. A title, a photo or a
 * held picture can last for any time. */
- (double)earliestStartWithMediaLength:(double)mediaLength;
- (double)latestEndWithMediaLength:(double)mediaLength;

/* The clip begins at t and still shows at every moment what it showed
 * before: the start of its media range, for a clip played backwards the
 * end of it, and its keyframes follow. */
- (void)setTimelineStartTime:(double)t;

- (void)setTimelineEndTime:(double)t;

/* A new, silent clip that holds the frame this media clip shows at timeline
 * time t for the given number of seconds. */
- (VEClip *)freezeFrameClipAtTimelineTime:(double)t duration:(double)seconds;

- (NSDictionary *)serializedRepresentation;

/* Replaces the source asset while preserving timeline position, trim range,
 * speed, effects, transitions, ducking, keyframes and all other edit
 * properties. Does not modify the old asset. */
- (void)replaceSourceWithAssetID:(NSString *)newAssetID;

@end
