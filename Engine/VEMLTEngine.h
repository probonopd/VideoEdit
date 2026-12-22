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
 * Transitions on the storyline (SPEC 16) are MLT playlist mixes: a
 * dissolve or wipe overlaps the two clips by its duration (the model lays
 * the storyline out that way), a dip mixes through a colour clip, and the
 * first and last clip fade from and to a colour clip; luma blends the
 * pictures and mix the sound. A clip on another
 * track has the same transitions between it and the film below, made by
 * its own filters; only the border of a move is left out there.
 *
 * Threading contract: owning thread only; see VEMediaEngine.h. */
@interface VEMLTEngine : NSObject <VEMediaEngine>

/* When YES, producers use proxy URLs for playback. When NO, use original URLs.
 * Export should always set this to NO. */
@property (nonatomic, assign) BOOL useProxies;

/* A render graph for an export whose frame size or frame rate need not
 * be the project's. Everything inside an MLT graph is counted in frames,
 * so a graph serialized at the project's rate and then encoded at another
 * one plays the film too fast or too slow; the graph is therefore built
 * on a copy of the project that carries the export's own profile, and
 * always from the original media rather than from proxies. Returns nil
 * with an error when the graph cannot be built. */
+ (NSString *)exportXMLStringForProject:(VEProject *)project
                                  width:(NSInteger)width
                                 height:(NSInteger)height
                                    fps:(double)fps
                                  error:(NSError **)error;

/* The project was edited. The graph is built again before the next
 * picture, sound or duration is asked for, and only then, so a slider may
 * send this for every step of a drag. Media stays open, which makes this
 * a matter of milliseconds. */
- (void)projectDidChange;

/* Why there is no picture: what synchronizeWithProject:error: said the
 * last time the graph was built, also when that happened because the
 * project was edited. Nil when the film can be shown. */
@property (nonatomic, readonly, retain) NSError *graphError;

/* The clips, by their unique IDs, whose file is gone or cannot be read, in
 * the order of the tracks. The film plays without them: a picture with
 * the name of the file is shown in their place, or the clip without the
 * effect whose file is missing. An export refuses with
 * VEMediaEngineErrorMissingMedia instead. Files are looked for whenever
 * the graph is built: send projectDidChange to look again. */
@property (nonatomic, readonly) NSArray<NSString *> *clipIDsWithoutMedia;

/* Why startAudioPlaybackAtTime: started nothing, or nil when it did or
 * when sound was turned off from outside. */
@property (nonatomic, readonly, retain) NSError *soundError;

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
- (void)updateBlendMode:(VEBlendMode)blendMode onClipWithID:(NSString *)clipID;
- (void)updateAudioGain:(double)gain onClipWithID:(NSString *)clipID;

/* Pictures already made for the viewer are kept, so scrubbing over the
 * same stretch again does not decode it again; these say how much. */
- (NSUInteger)frameCacheByteCount;
- (NSUInteger)frameCacheByteLimit;

@end
