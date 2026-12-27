/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MainWindowController.h"

/* The tag of -flipClip:. */
enum
{
  VEClipFlipHorizontal = 0,
  VEClipFlipVertical = 1
};

/* What the items of VEClipMenu do. The value is in the sender's tag or
 * represented object, as noted there; a toggle turns the setting on unless
 * every selected clip has it already. */
@interface MainWindowController (Clips)

- (void)setClipSpeed:(id)sender;
/* What the Timeline menu does to the current track. */
- (void)toggleTrackMuted:(id)sender;
- (void)toggleTrackSoloed:(id)sender;
- (void)toggleTrackHidden:(id)sender;
- (void)showSpeedDialog:(id)sender;
- (void)goToPreviousKeyframe:(id)sender;
- (void)goToNextKeyframe:(id)sender;
- (void)removeKeyframe:(id)sender;
- (void)toggleClipReversed:(id)sender;
- (void)toggleClipKeepsPitch:(id)sender;

- (void)toggleClipMuted:(id)sender;
- (void)setClipVolume:(id)sender;
- (void)toggleClipFadeIn:(id)sender;
- (void)toggleClipFadeOut:(id)sender;
- (void)toggleClipVoiceEnhanced:(id)sender;
- (void)toggleClipNormalized:(id)sender;
- (void)resetClipVolume:(id)sender;

/* For clips without a speed; the others have -showSpeedDialog:. */
- (void)showDurationDialog:(id)sender;
- (void)addKeystrokeCaptions:(id)sender;
- (void)zoomToArea:(id)sender;
- (void)hideArea:(id)sender;
- (void)matchColor:(id)sender;
- (void)setWhiteBalance:(id)sender;
- (void)hideAreaFromPlayhead:(id)sender;
- (void)zoomToClicks:(id)sender;
- (void)removeZoom:(id)sender;
- (void)shortenWaiting:(id)sender;
- (void)endClipsWithFilm:(id)sender;
- (void)locateMissingMedia:(id)sender;

- (void)rotateClip:(id)sender;
- (void)flipClip:(id)sender;
/* The tag is whether the picture fills the frame. */
- (void)setClipFillsFrame:(id)sender;
- (void)resetClipRotation:(id)sender;

- (void)toggleClipEffect:(id)sender;
- (void)applyClipLook:(id)sender;
- (void)removeClipEffects:(id)sender;

- (void)chooseClipTransition:(id)sender;
- (void)toggleClipPictureFadeIn:(id)sender;
- (void)toggleClipPictureFadeOut:(id)sender;
- (void)removeClipTransitions:(id)sender;

- (void)editClipTitle:(id)sender;
- (void)setClipColorLabel:(id)sender;
- (void)showClipInInspector:(id)sender;

/* On for a setting all selected clips have, mixed for one that some have,
 * off otherwise; also for the items that are not about clips. */
- (NSInteger)stateOfItem:(NSMenuItem *)item;

@end
