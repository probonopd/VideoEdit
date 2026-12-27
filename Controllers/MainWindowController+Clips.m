/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MainWindowController+Clips.h"

#import "VideoDocument.h"
#import "TimelineController+ClipSettings.h"
#import "TimelineController+Color.h"
#import "TimelineController+Recording.h"
#import "TimelineController+Suggestions.h"
#import "InspectorController.h"
#import "ViewerController.h"
#import "VEClip+Frame.h"
#import "VEMediaBrowserView.h"
#import "VETimelineView.h"
#import "VEEffectCatalog.h"

@implementation MainWindowController (Clips)

/* Mixed when only some of the clips pass. */
static NSInteger StateOfClips(NSArray<VEClip *> *clips,
                              BOOL (^test)(VEClip *clip))
{
  NSUInteger passed = 0;
  for (VEClip *clip in clips)
    if (test(clip))
      passed++;
  if (passed == 0)
    return NSOffState;
  return passed == [clips count] ? NSOnState : NSMixedState;
}

- (NSInteger)stateOfItem:(NSMenuItem *)item
{
  TimelineController *timeline = self.veDocument.timelineController;
  SEL action = [item action];
  NSInteger tag = [item tag];
  id object = [item representedObject];

  VETrack *track = self.timelineView.currentTrack;
  if (sel_isEqual(action, @selector(toggleTrackMuted:)))
    return track.muted ? NSOnState : NSOffState;
  if (sel_isEqual(action, @selector(toggleTrackSoloed:)))
    return track.soloed ? NSOnState : NSOffState;
  if (sel_isEqual(action, @selector(toggleTrackHidden:)))
    return track.hidden ? NSOnState : NSOffState;
  if (sel_isEqual(action, @selector(setClipSpeed:)))
    return StateOfClips([timeline selectedClipsWithSpeed], ^BOOL(VEClip *clip) {
      return fabs(clip.speed - tag / 100.0) < 1e-6;
    });
  if (sel_isEqual(action, @selector(toggleClipReversed:)))
    return StateOfClips([timeline selectedClipsWithSpeed], ^BOOL(VEClip *clip) {
      return clip.isReversed;
    });
  if (sel_isEqual(action, @selector(toggleClipKeepsPitch:)))
    return StateOfClips([timeline selectedClipsWithSpeed], ^BOOL(VEClip *clip) {
      return clip.keepsPitch;
    });
  if (sel_isEqual(action, @selector(toggleClipMuted:)))
    return StateOfClips([timeline selectedClipsWithSound], ^BOOL(VEClip *clip) {
      return clip.muted;
    });
  if (sel_isEqual(action, @selector(setClipVolume:)))
    return StateOfClips([timeline selectedClipsWithSound], ^BOOL(VEClip *clip) {
      return fabs(clip.volume - tag / 100.0) < 1e-6;
    });
  if (sel_isEqual(action, @selector(toggleClipFadeIn:)))
    return StateOfClips([timeline selectedClipsWithSound], ^BOOL(VEClip *clip) {
      return clip.fadeInSeconds > 0.0;
    });
  if (sel_isEqual(action, @selector(toggleClipFadeOut:)))
    return StateOfClips([timeline selectedClipsWithSound], ^BOOL(VEClip *clip) {
      return clip.fadeOutSeconds > 0.0;
    });
  if (sel_isEqual(action, @selector(toggleClipPictureFadeIn:)))
    return StateOfClips([timeline selectedClipsWithPicture], ^BOOL(VEClip *clip) {
      return clip.opacityFadeInDuration > 0.0;
    });
  if (sel_isEqual(action, @selector(toggleClipPictureFadeOut:)))
    return StateOfClips([timeline selectedClipsWithPicture], ^BOOL(VEClip *clip) {
      return clip.opacityFadeOutDuration > 0.0;
    });
  if (sel_isEqual(action, @selector(toggleClipVoiceEnhanced:)))
    return StateOfClips([timeline selectedClipsWithSound], ^BOOL(VEClip *clip) {
      return clip.enhancesVoice;
    });
  if (sel_isEqual(action, @selector(toggleClipNormalized:)))
    return StateOfClips([timeline selectedClipsWithSound], ^BOOL(VEClip *clip) {
      return [timeline isNormalized: clip];
    });
  if (sel_isEqual(action, @selector(flipClip:)))
    return StateOfClips([timeline selectedClipsWithPicture], ^BOOL(VEClip *clip) {
      return tag == VEClipFlipHorizontal ? clip.flipHorizontal
                                         : clip.flipVertical;
    });
  if (sel_isEqual(action, @selector(setClipFillsFrame:)))
    return StateOfClips([timeline selectedClipsOfOtherShape],
                        ^BOOL(VEClip *clip) {
      return [clip coversFrame] == (tag != 0);
    });
  if (sel_isEqual(action, @selector(toggleClipEffect:)))
    return StateOfClips([timeline selectedClipsWithPicture], ^BOOL(VEClip *clip) {
      return [timeline clip: clip hasEffectWithID: object];
    });
  if (sel_isEqual(action, @selector(setClipColorLabel:)))
    return StateOfClips([[self timelineView] selectedClips],
                        ^BOOL(VEClip *clip) {
      return [clip.colorLabelHex length] == 0 ? object == nil
        : [clip.colorLabelHex isEqualToString: object];
    });

  if (sel_isEqual(action, @selector(toggleSnapping:)))
    return [[self timelineView] isSnappingEnabled] ? NSOnState : NSOffState;
  if (sel_isEqual(action, @selector(toggleInspector:)))
    return [self isInspectorVisible] ? NSOnState : NSOffState;
  if (sel_isEqual(action, @selector(setGridInterval:)))
    return [self timelineView].gridInterval == tag / 100.0 ? NSOnState
                                                           : NSOffState;
  if (sel_isEqual(action, @selector(setSafeAreaMode:)))
    return [self.viewerController safeAreaMode] == tag ? NSOnState : NSOffState;
  if (sel_isEqual(action, @selector(sortByTag:)))
    return [[self mediaBrowser] sortTag] == tag ? NSOnState : NSOffState;
  return NSOffState;
}

/* Choosing an item that is only partly on turns it on for all. */
- (BOOL)valueAfterToggling:(id)sender
{
  return [self stateOfItem: sender] != NSOnState;
}

#pragma mark - Track

- (void)toggleTrackMuted:(id)sender
{
  (void)sender;
  [self.timelineView toggleMuteForTrack: self.timelineView.currentTrack];
}

- (void)toggleTrackSoloed:(id)sender
{
  (void)sender;
  [self.timelineView toggleSoloForTrack: self.timelineView.currentTrack];
}

- (void)toggleTrackHidden:(id)sender
{
  (void)sender;
  [self.timelineView toggleHiddenForTrack: self.timelineView.currentTrack];
}

#pragma mark - Speed

- (void)setClipSpeed:(id)sender
{
  [self.veDocument.timelineController
    setSpeedForSelectedClips: [sender tag] / 100.0];
}

- (void)showSpeedDialog:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController showSpeedDialog];
}

- (void)toggleClipReversed:(id)sender
{
  [self.veDocument.timelineController
    setReversedForSelectedClips: [self valueAfterToggling: sender]];
}

- (void)toggleClipKeepsPitch:(id)sender
{
  [self.veDocument.timelineController
    setKeepsPitchForSelectedClips: [self valueAfterToggling: sender]];
}

#pragma mark - Keyframes

- (void)goToPreviousKeyframe:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController goToKeyframeInDirection: -1];
}

- (void)goToNextKeyframe:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController goToKeyframeInDirection: 1];
}

- (void)removeKeyframe:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController removeKeyframeAtPlayhead];
}

#pragma mark - Volume

- (void)toggleClipMuted:(id)sender
{
  [self.veDocument.timelineController
    setMutedForSelectedClips: [self valueAfterToggling: sender]];
}

- (void)setClipVolume:(id)sender
{
  [self.veDocument.timelineController
    setVolumeForSelectedClips: [sender tag] / 100.0];
}

- (void)toggleClipFadeIn:(id)sender
{
  [self.veDocument.timelineController setFadeInForSelectedClips:
    [self valueAfterToggling: sender] ? VEMenuFadeSeconds : 0.0];
}

- (void)toggleClipFadeOut:(id)sender
{
  [self.veDocument.timelineController setFadeOutForSelectedClips:
    [self valueAfterToggling: sender] ? VEMenuFadeSeconds : 0.0];
}

- (void)toggleClipVoiceEnhanced:(id)sender
{
  [self.veDocument.timelineController
    setEnhancesVoiceForSelectedClips: [self valueAfterToggling: sender]];
}

- (void)toggleClipNormalized:(id)sender
{
  [self.veDocument.timelineController
    setNormalizedForSelectedClips: [self valueAfterToggling: sender]];
}

- (void)resetClipVolume:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController resetVolumeForSelectedClips];
}

#pragma mark - Length

- (void)showDurationDialog:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController showDurationDialog];
}

/* After the menu's own tracking has ended; the dialog is modal. */
- (void)locateMissingMedia:(id)sender
{
  (void)sender;
  [self.veDocument performSelector: @selector(showRelinkDialog)
                        withObject: nil
                        afterDelay: 0.0];
}

- (void)zoomToArea:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController chooseAreaToZoomTo];
}

- (void)hideAreaFromPlayhead:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController chooseAreaToHideFromPlayhead: YES];
}

- (void)zoomToClicks:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController suggestZoomsToClicks];
}

- (void)removeZoom:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController removeZoom];
}

- (void)shortenWaiting:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController suggestShorterWaiting];
}

- (void)hideArea:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController chooseAreaToHideFromPlayhead: NO];
}

- (void)addKeystrokeCaptions:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController addKeystrokeCaptionsToSelectedClip];
}

- (void)endClipsWithFilm:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController endSelectedClipsWithFilm];
}

#pragma mark - Rotate and flip

- (void)rotateClip:(id)sender
{
  [self.veDocument.timelineController rotateSelectedClipsBy: [sender tag]];
}

- (void)flipClip:(id)sender
{
  BOOL flipped = [self valueAfterToggling: sender];
  if ([sender tag] == VEClipFlipHorizontal)
    [self.veDocument.timelineController
      setFlippedHorizontallyForSelectedClips: flipped];
  else
    [self.veDocument.timelineController
      setFlippedVerticallyForSelectedClips: flipped];
}

- (void)setClipFillsFrame:(id)sender
{
  [self.veDocument.timelineController
    setFillsFrameForSelectedClips: [sender tag] != 0];
}

- (void)resetClipRotation:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController resetRotationForSelectedClips];
}

#pragma mark - Effects

/* A new effect starts at neutral values; the inspector has the sliders
 * that make it visible, so it is brought up with it. */
- (void)toggleClipEffect:(id)sender
{
  TimelineController *timeline = self.veDocument.timelineController;
  NSString *effectID = [sender representedObject];
  if (![self valueAfterToggling: sender])
    {
      [timeline removeEffectWithIDFromSelectedClips: effectID];
      return;
    }
  if ([[VEEffectCatalog definitionForEffectID: effectID] needsFile])
    {
      [timeline chooseFileForEffectWithID: effectID];
      return;
    }
  [timeline addEffectWithIDToSelectedClips: effectID file: nil];
  [self showClipInInspector: sender];
  [self.veDocument.inspectorController revealSection: @"effects"];
}

- (void)applyClipLook:(id)sender
{
  [self.veDocument.timelineController
    addLookWithIDToSelectedClips: [sender representedObject]];
}

- (void)matchColor:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController matchColorToPreviousClip];
}

- (void)setWhiteBalance:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController chooseAreaToBalance];
}

- (void)removeClipEffects:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController removeEffectsFromSelectedClips];
}

#pragma mark - Transitions

- (void)chooseClipTransition:(id)sender
{
  VEClip *clip = [[self timelineView] firstSelectedClip];
  [self.veDocument.timelineController
    chooseTransitionForClipWithID: clip.uniqueID
                             edge: [sender tag]];
}

- (void)toggleClipPictureFadeIn:(id)sender
{
  [self.veDocument.timelineController setPictureFadeInForSelectedClips:
    [self valueAfterToggling: sender] ? VEMenuFadeSeconds : 0.0];
}

- (void)toggleClipPictureFadeOut:(id)sender
{
  [self.veDocument.timelineController setPictureFadeOutForSelectedClips:
    [self valueAfterToggling: sender] ? VEMenuFadeSeconds : 0.0];
}

- (void)removeClipTransitions:(id)sender
{
  (void)sender;
  [self.veDocument.timelineController removeTransitionsOfSelectedClips];
}

#pragma mark - Other

- (void)editClipTitle:(id)sender
{
  (void)sender;
  VEClip *clip = [[self timelineView] firstSelectedClip];
  [self.veDocument.timelineController
    showTitleEditorForClipWithID: clip.uniqueID];
}

- (void)setClipColorLabel:(id)sender
{
  [self.veDocument.timelineController
    setLabelColorHex: [sender representedObject] onSelectedClips: YES];
}

- (void)showClipInInspector:(id)sender
{
  if (![self isInspectorVisible])
    [self toggleInspector: sender];
  [self.veDocument.timelineController timelineViewDidChangeSelection: nil];
}

@end
