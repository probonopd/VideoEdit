/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

#import "VEMediaEngine.h"
#import "VEAutoMotionPreset.h"
#import "VEClip.h"

/* MLT-backed implementation of VEMediaEngine (SPEC 26/36).
 *
 * Graph layout after synchronizeWithProject::
 *
 *   tractor
 *    +- field/multitrack
 *        track 0            colour:black background (guarantees a full
 *        |                   frame even for empty or gapped timelines)
 *        track 1            playlist of main-storyline clip producers
 *        tracks 2..n        playlists of Overlay / Titles / Music clips,
 *                            each composited onto the stack with a
 *                            qtblend transition whose animated rect opacity
 *                            carries per-clip opacity plus fades
 *
 * Transitions between adjacent main-line clips are rendered as boundary
 * brightness fades through black: the model keeps the storyline as one gap
 * less playlist, so neighbouring frames never coexist in the graph and a
 * true cross-dissolve would require re-timing clips behind the user's
 * back. Fading both sides of the boundary renders deterministically and is
 * exactly the fade-to-black/fade-from-black behaviour SPEC 16 lists.
 *
 * Threading contract: owning thread only; see VEMediaEngine.h. */
@interface VEMLTEngine : NSObject <VEMediaEngine>

/* When YES, producers use proxy URLs for playback. When NO, use original URLs.
 * Export should always set this to NO. */
@property (nonatomic, assign) BOOL useProxies;

- (void)updateVolume:(double)volume onClipWithID:(NSString *)clipID;
- (void)updateOpacity:(double)opacity onClipWithID:(NSString *)clipID;
- (void)updateEffectAtIndex:(NSUInteger)index onClipWithID:(NSString *)clipID;
- (void)updateSpeed:(double)speed onClipWithID:(NSString *)clipID;
- (void)updateFadeIn:(double)fadeIn onClipWithID:(NSString *)clipID;
- (void)updateFadeOut:(double)fadeOut onClipWithID:(NSString *)clipID;
- (void)updateOpacityFadeIn:(double)fadeIn onClipWithID:(NSString *)clipID;
- (void)updateOpacityFadeOut:(double)fadeOut onClipWithID:(NSString *)clipID;
- (void)updateAutoMotionPreset:(VEAutoMotionPreset)preset onClipWithID:(NSString *)clipID;
- (void)updateDuckingOnClipWithID:(NSString *)clipID;
- (void)updateAudioEffectAtIndex:(NSUInteger)index onClipWithID:(NSString *)clipID;
- (void)updateFlipHorizontal:(BOOL)flip onClipWithID:(NSString *)clipID;
- (void)updateFlipVertical:(BOOL)flip onClipWithID:(NSString *)clipID;
- (void)updateRotationDegrees:(double)degrees onClipWithID:(NSString *)clipID;
- (void)updateBlendMode:(VEBlendMode)blendMode onClipWithID:(NSString *)clipID;
- (void)updateAudioGain:(double)gain onClipWithID:(NSString *)clipID;

@end
