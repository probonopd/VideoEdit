/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController.h"
#import "VEClip.h"

/* The speeds a clip can be given. */

/* How long a fade chosen from the menu takes. */
extern const double VEMenuFadeSeconds;

/* Settings of the selected clips, for the menus, the clip's badge and the
 * inspector. Each call changes every selected clip it can apply to as one
 * undo step, brings timeline and viewer up to date, and leaves clips alone
 * that cannot have the setting (a title has no speed, a photo no sound).
 * With no such clip selected it does nothing; ask first which there are. */
@interface TimelineController (ClipSettings)

/* The selected clips that move, so they have a speed: no titles, photos or
 * freeze frames. */
- (NSArray<VEClip *> *)selectedClipsWithSpeed;
/* Those with sound to change. */
- (NSArray<VEClip *> *)selectedClipsWithSound;
/* Those with a picture, titles included. */
- (NSArray<VEClip *> *)selectedClipsWithPicture;

/* One undo step for a change to several clips. */
- (void)changeClips:(NSArray<VEClip *> *)clips
              named:(NSString *)name
           mutation:(void (^)(VEClip *clip))mutation;

/* The time in the film of the keyframe before (-1), at (0) or after (1) the
 * playhead, in the one clip that is selected; nil when there is none. */
- (NSNumber *)keyframeInDirection:(NSInteger)direction;
- (void)goToKeyframeInDirection:(NSInteger)direction;
- (void)removeKeyframeAtPlayhead;

/* Raises NSInvalidArgumentException outside of VESlowestSpeed and VEFastestSpeed. */
- (void)setSpeedForSelectedClips:(double)speed;
- (void)setSpeedForSelectedClips:(double)speed keepsPitch:(BOOL)keepsPitch;
- (void)setReversedForSelectedClips:(BOOL)reversed;
- (void)setKeepsPitchForSelectedClips:(BOOL)keepsPitch;
/* Asks for a speed or a new duration, once the menu or button that wants
 * it is done with its own event. */
- (void)showSpeedDialog;

/* Those that stand still, so their length can be anything: titles, photos
 * and freeze frames. */
- (NSArray<VEClip *> *)selectedClipsWithoutSpeed;
/* Makes clips last this long, or as long as their media does. */
- (void)setDuration:(double)seconds
           forClips:(NSArray<VEClip *> *)clips
              named:(NSString *)name;
/* The clips that would change by that. */
- (NSArray<VEClip *> *)clips:(NSArray<VEClip *> *)clips
             withoutDuration:(double)seconds;
/* Asks how long the clips without a speed should last, once the menu that
 * wants it is done with its own event. */
- (void)showDurationDialog;

/* The selected sounds beside the storyline that go on after its last
 * picture; they can be made to end with it, fading out. */
- (NSArray<VEClip *> *)selectedClipsOutlastingFilm;
- (void)endSelectedClipsWithFilm;

- (void)setMutedForSelectedClips:(BOOL)muted;
- (void)setVolumeForSelectedClips:(double)volume;
/* Of the sound. 0 takes the fade away; no fade is longer than half of its clip. */
- (void)setFadeInForSelectedClips:(double)seconds;
- (void)setFadeOutForSelectedClips:(double)seconds;
- (BOOL)isNormalized:(VEClip *)clip;
- (void)setNormalizedForSelectedClips:(BOOL)normalized;
/* The voice cleaned, leveled and limited, or as it was recorded. */
- (void)setEnhancesVoiceForSelectedClips:(BOOL)enhances;
/* Whether volume, mute or fades are different from what a new clip has. */
- (BOOL)hasChangedVolume:(VEClip *)clip;
/* Full volume, not muted, no fades. */
- (void)resetVolumeForSelectedClips;

/* Clockwise. */
- (void)rotateSelectedClipsBy:(double)degrees;
/* Clips whose picture has another shape than the frame of the film: they
 * are fitted into it or fill it. */
- (NSArray<VEClip *> *)selectedClipsOfOtherShape;
- (void)setFillsFrameForSelectedClips:(BOOL)fills;

- (void)setFlippedHorizontallyForSelectedClips:(BOOL)flipped;
- (void)setFlippedVerticallyForSelectedClips:(BOOL)flipped;
- (void)resetRotationForSelectedClips;

/* The picture comes out of black, or goes into it. */
- (void)setPictureFadeInForSelectedClips:(double)seconds;
- (void)setPictureFadeOutForSelectedClips:(double)seconds;

- (BOOL)clip:(VEClip *)clip hasEffectWithID:(NSString *)effectID;
/* Clips that have the effect already keep it as it is set. The file is for
 * the effects that work from one, nil for the others. */
- (void)addEffectWithIDToSelectedClips:(NSString *)effectID
                                  file:(NSString *)path;
/* The same for an effect that needs a file, asking for it first, once the
 * menu that wants it is done with its own event. */
- (void)chooseFileForEffectWithID:(NSString *)effectID;
- (void)removeEffectWithIDFromSelectedClips:(NSString *)effectID;
- (void)addLookWithIDToSelectedClips:(NSString *)presetID;
- (void)removeEffectsFromSelectedClips;

/* Whether there is a transition at either end of a selected clip. */
- (BOOL)selectedClipsHaveTransitions;
- (void)removeTransitionsOfSelectedClips;

@end
