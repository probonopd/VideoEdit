/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController+ClipSettings.h"

#import "VEErrorPanel.h"
#import "VideoDocument.h"
#import "VETimelineView.h"
#import "VEProject.h"
#import "VEProject+Clips.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VEAudioEffect.h"
#import "VEEffectCatalog.h"
#import "VEKeyframes.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEClip+Edits.h"
#import "VEClip+Effects.h"
#import "VEFilmEdits.h"
#import "VESpeedCommand.h"
#import "VESpeedDialog.h"
#import "VEDurationDialog.h"
#import "VEVoiceCache.h"

const double VEMenuFadeSeconds = 1.0;

/* How long the music takes to go away at the end of the film. */
static const double kEndFadeSeconds = 2.0;
/* Lengths nearer than this are the same. */
static const double kSameLength = 1e-6;

/* The loudness clips are evened out to, the one broadcasts are mixed to. */
static const double kNormalLoudness = -23.0;

static void RemoveNormalize(VEClip *clip)
{
  for (NSUInteger i = [clip.audioEffects count]; i > 0; i--)
    if ([clip.audioEffects[i - 1] effectType] == VEAudioEffectTypeNormalize)
      [clip.audioEffects removeObjectAtIndex: i - 1];
}

@implementation TimelineController (ClipSettings)

#pragma mark - Which clips

- (NSArray<VEClip *> *)selectedClipsPassing:(BOOL (^)(VEProject *project,
                                                      VEClip *clip))test
{
  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (VEClip *clip in [[self timelineView] selectedClips])
    if (test(self.document.project, clip))
      [clips addObject: clip];
  return clips;
}

- (NSArray<VEClip *> *)selectedClipsWithSpeed
{
  return [self selectedClipsPassing: ^BOOL(VEProject *project, VEClip *clip) {
    return ![project isStill: clip];
  }];
}

- (NSArray<VEClip *> *)selectedClipsWithSound
{
  return [self selectedClipsPassing: ^BOOL(VEProject *project, VEClip *clip) {
    return [project hasSound: clip];
  }];
}

- (NSArray<VEClip *> *)selectedClipsWithPicture
{
  return [self selectedClipsPassing: ^BOOL(VEProject *project, VEClip *clip) {
    return [project hasPicture: clip];
  }];
}

- (void)changeClips:(NSArray<VEClip *> *)clips
              named:(NSString *)name
           mutation:(void (^)(VEClip *clip))mutation
{
  if ([clips count] == 0)
    return;
  [self.document.commandStack executeCommand:
    [VEFilmEdits commandToChangeClips: clips
                            inProject: self.document.project
                                 name: name
                             mutation: mutation]];
  [self refreshAfterModelChange: self];
}

#pragma mark - Keyframes

- (NSNumber *)keyframeInDirection:(NSInteger)direction
{
  NSArray<VEClip *> *selected = [self.timelineView selectedClips];
  if ([selected count] != 1)
    {
      return nil;
    }
  VEClip *clip = selected[0];
  double now = [self playheadTime];
  double near = 0.5 / self.document.project.settings.fps;
  NSNumber *found = nil;
  for (NSNumber *time in [clip keyframeTimes])
    {
      double at = clip.timelineStart + [time doubleValue];
      if (direction == 0 ? fabs(at - now) < near
          : direction > 0 ? at > now + near : at < now - near)
        {
          found = @(at);
          if (direction >= 0)
            {
              break;
            }
        }
    }
  return found;
}

- (void)goToKeyframeInDirection:(NSInteger)direction
{
  NSNumber *time = [self keyframeInDirection: direction];
  if (time != nil)
    {
      [self movePlayheadTo: [time doubleValue]];
    }
}

- (void)removeKeyframeAtPlayhead
{
  NSNumber *time = [self keyframeInDirection: 0];
  if (time == nil)
    {
      return;
    }
  double near = 0.5 / self.document.project.settings.fps;
  [self changeClips: [self.timelineView selectedClips]
              named: _(@"Remove Keyframe")
           mutation: ^(VEClip *clip) {
    [clip removeKeyframesNear: [time doubleValue] - clip.timelineStart
                       within: near];
  }];
}

#pragma mark - Speed

- (void)changeSpeedForSelectedClips:(double)speed
                         keepsPitch:(NSNumber *)keepsPitch
{
  [self.document.commandStack executeCommand:
    [[[VESpeedCommand alloc] initWithProject: self.document.project
                                       clips: [self selectedClipsWithSpeed]
                                       speed: speed
                                  keepsPitch: keepsPitch] autorelease]];
  [self refreshAfterModelChange: self];
}

- (void)setSpeedForSelectedClips:(double)speed
{
  [self changeSpeedForSelectedClips: speed keepsPitch: nil];
}

- (void)setSpeedForSelectedClips:(double)speed keepsPitch:(BOOL)keepsPitch
{
  [self changeSpeedForSelectedClips: speed keepsPitch: @(keepsPitch)];
}

- (void)setReversedForSelectedClips:(BOOL)reversed
{
  [self changeClips: [self selectedClipsWithSpeed]
              named: _(@"Reverse")
           mutation: ^(VEClip *clip) { clip.reversed = reversed; }];
}

- (void)setKeepsPitchForSelectedClips:(BOOL)keepsPitch
{
  [self changeClips: [self selectedClipsWithSpeed]
              named: _(@"Keep Pitch")
           mutation: ^(VEClip *clip) { clip.keepsPitch = keepsPitch; }];
}

/* Usually called from a menu, whose own event loop is still running; a
 * second modal loop inside it corrupts AppKit's modal session. */
- (void)showSpeedDialog
{
  [self performSelector: @selector(runSpeedDialog)
             withObject: nil
             afterDelay: 0.0];
}

- (void)runSpeedDialog
{
  NSArray<VEClip *> *clips = [self selectedClipsWithSpeed];
  if ([clips count] == 0)
    return;
  double sourceSeconds = 0.0;
  for (VEClip *clip in clips)
    sourceSeconds += [clip sourceDuration];

  VESpeedDialog *dialog =
    [[VESpeedDialog alloc] initWithSpeed: [clips.firstObject speed]
                              keepsPitch: [clips.firstObject keepsPitch]
                           sourceSeconds: sourceSeconds
                               clipCount: [clips count]
                            minimumSpeed: VESlowestSpeed
                            maximumSpeed: VEFastestSpeed
                                     fps: self.document.project.settings.fps];
  if ([dialog runModal])
    [self setSpeedForSelectedClips: dialog.speed
                        keepsPitch: dialog.keepsPitch];
  [dialog release];
}

#pragma mark - Length

- (NSArray<VEClip *> *)selectedClipsWithoutSpeed
{
  return [self selectedClipsPassing: ^BOOL(VEProject *project, VEClip *clip) {
    return [project isStill: clip];
  }];
}

- (NSArray<VEClip *> *)clips:(NSArray<VEClip *> *)clips
             withoutDuration:(double)seconds
{
  NSMutableArray<VEClip *> *different = [NSMutableArray array];
  for (VEClip *clip in clips)
    if (fabs([self.document.project endOfClip: clip withDuration: seconds]
             - clip.timelineEnd) > kSameLength)
      [different addObject: clip];
  return different;
}

- (void)setDuration:(double)seconds
           forClips:(NSArray<VEClip *> *)clips
              named:(NSString *)name
{
  VEProject *project = self.document.project;
  [self changeClips: [self clips: clips withoutDuration: seconds]
              named: name
           mutation: ^(VEClip *clip) {
             [clip setTimelineEndTime: [project endOfClip: clip
                                             withDuration: seconds]];
           }];
}

- (void)showDurationDialog
{
  [self performSelector: @selector(runDurationDialog)
             withObject: nil
             afterDelay: 0.0];
}

- (void)runDurationDialog
{
  NSArray<VEClip *> *clips = [self selectedClipsWithoutSpeed];
  if ([clips count] == 0)
    return;
  VEDurationDialog *dialog =
    [[VEDurationDialog alloc] initWithSeconds: [clips[0] timelineDuration]
                                    clipCount: [clips count]
                                      minimum: VEShortestClip
                                      maximum: VELongestStill
                                          fps: self.document.project.settings.fps];
  if ([dialog runModal])
    [self setDuration: dialog.seconds
             forClips: clips
                named: _(@"Change Duration")];
  [dialog release];
}

- (double)endOfStoryline
{
  return [[self.document.project.timeline.mainTrack.clips
            valueForKeyPath: @"@max.timelineEnd"] doubleValue];
}

- (NSArray<VEClip *> *)selectedClipsOutlastingFilm
{
  VETimeline *timeline = self.document.project.timeline;
  double end = [self endOfStoryline];
  return [self selectedClipsPassing: ^BOOL(VEProject *project, VEClip *clip) {
    return ![project hasPicture: clip]
           && [timeline trackContainingClipID: clip.uniqueID].kind
                != VETrackKindMain
           && clip.timelineStart < end - VEShortestClip
           && clip.timelineEnd > end + kSameLength;
  }];
}

- (void)endSelectedClipsWithFilm
{
  double end = [self endOfStoryline];
  [self changeClips: [self selectedClipsOutlastingFilm]
              named: _(@"End with Film")
           mutation: ^(VEClip *clip) {
             [clip setTimelineEndTime: end];
             clip.fadeOutSeconds = MIN(kEndFadeSeconds,
                                       [clip timelineDuration] / 2.0);
           }];
}

#pragma mark - Volume

- (void)setMutedForSelectedClips:(BOOL)muted
{
  [self changeClips: [self selectedClipsWithSound]
              named: muted ? _(@"Mute") : _(@"Unmute")
           mutation: ^(VEClip *clip) { clip.muted = muted; }];
}

- (void)setVolumeForSelectedClips:(double)volume
{
  [self changeClips: [self selectedClipsWithSound]
              named: _(@"Set Volume")
           mutation: ^(VEClip *clip) {
             [clip playAtVolume: volume];
           }];
}

- (void)setFadeInForSelectedClips:(double)seconds
{
  [self changeClips: [self selectedClipsWithSound]
              named: _(@"Audio Fade In")
           mutation: ^(VEClip *clip) {
             clip.fadeInSeconds = MIN(seconds, [clip timelineDuration] / 2.0);
           }];
}

- (void)setFadeOutForSelectedClips:(double)seconds
{
  [self changeClips: [self selectedClipsWithSound]
              named: _(@"Audio Fade Out")
           mutation: ^(VEClip *clip) {
             clip.fadeOutSeconds = MIN(seconds, [clip timelineDuration] / 2.0);
           }];
}

- (BOOL)isNormalized:(VEClip *)clip
{
  for (VEAudioEffect *effect in clip.audioEffects)
    if (effect.enabled && effect.effectType == VEAudioEffectTypeNormalize)
      return YES;
  return NO;
}

- (void)setEnhancesVoiceForSelectedClips:(BOOL)enhances
{
  [self changeClips: [self selectedClipsWithSound]
              named: _(@"Enhance Voice")
           mutation: ^(VEClip *clip) {
             [VEVoiceRequest setEnhancesVoice: enhances ofClip: clip];
           }];
}

- (void)setNormalizedForSelectedClips:(BOOL)normalized
{
  [self changeClips: [self selectedClipsWithSound]
              named: _(@"Normalize Loudness")
           mutation: ^(VEClip *clip) {
             RemoveNormalize(clip);
             if (!normalized)
               return;
             [clip addAudioEffectWithID:
                     [VEAudioEffect effectIDForType: VEAudioEffectTypeNormalize]
                                 values: @{ @"target": @(kNormalLoudness) }];
           }];
}

- (BOOL)hasChangedVolume:(VEClip *)clip
{
  return clip.volume != 1.0 || clip.audioGain != 1.0 || clip.muted
         || clip.fadeInSeconds > 0.0 || clip.fadeOutSeconds > 0.0
         || !clip.volumeKeyframes.isEmpty || [self isNormalized: clip];
}

- (void)resetVolumeForSelectedClips
{
  [self changeClips: [self selectedClipsWithSound]
              named: _(@"Reset Volume")
           mutation: ^(VEClip *clip) {
             [clip playAtVolume: 1.0];
             clip.audioGain = 1.0;
             clip.fadeInSeconds = 0.0;
             clip.fadeOutSeconds = 0.0;
             RemoveNormalize(clip);
           }];
}

#pragma mark - Rotate and flip

- (void)rotateSelectedClipsBy:(double)degrees
{
  [self changeClips: [self selectedClipsWithPicture]
              named: _(@"Rotate")
           mutation: ^(VEClip *clip) {
             [clip rotateBy: degrees];
           }];
}

- (NSArray<VEClip *> *)selectedClipsOfOtherShape
{
  return [self selectedClipsPassing: ^BOOL(VEProject *project, VEClip *clip) {
    return [project hasOtherShape: clip];
  }];
}

- (void)setFillsFrameForSelectedClips:(BOOL)fills
{
  [self changeClips: [self selectedClipsOfOtherShape]
              named: _(@"Spatial Conform")
           mutation: ^(VEClip *clip) { clip.fillsFrame = fills; }];
}

- (void)setFlippedHorizontallyForSelectedClips:(BOOL)flipped
{
  [self changeClips: [self selectedClipsWithPicture]
              named: _(@"Flip Horizontally")
           mutation: ^(VEClip *clip) { clip.flipHorizontal = flipped; }];
}

- (void)setFlippedVerticallyForSelectedClips:(BOOL)flipped
{
  [self changeClips: [self selectedClipsWithPicture]
              named: _(@"Flip Vertically")
           mutation: ^(VEClip *clip) { clip.flipVertical = flipped; }];
}

- (void)resetRotationForSelectedClips
{
  [self changeClips: [self selectedClipsWithPicture]
              named: _(@"Reset Rotation")
           mutation: ^(VEClip *clip) {
             clip.rotationDegrees = 0.0;
             clip.flipHorizontal = NO;
             clip.flipVertical = NO;
           }];
}

- (void)setPictureFadeInForSelectedClips:(double)seconds
{
  [self changeClips: [self selectedClipsWithPicture]
              named: _(@"Video Fade In")
           mutation: ^(VEClip *clip) {
             clip.opacityFadeInDuration =
               MIN(seconds, [clip timelineDuration] / 2.0);
           }];
}

- (void)setPictureFadeOutForSelectedClips:(double)seconds
{
  [self changeClips: [self selectedClipsWithPicture]
              named: _(@"Video Fade Out")
           mutation: ^(VEClip *clip) {
             clip.opacityFadeOutDuration =
               MIN(seconds, [clip timelineDuration] / 2.0);
           }];
}

#pragma mark - Effects

- (BOOL)clip:(VEClip *)clip hasEffectWithID:(NSString *)effectID
{
  return [clip effectWithID: effectID occurrence: 1] != nil;
}

- (void)addEffectWithIDToSelectedClips:(NSString *)effectID
                                  file:(NSString *)path
{
  if (![VEEffectCatalog containsEffectWithID: effectID])
    [NSException raise: NSInvalidArgumentException
                format: @"There is no effect %@", effectID];
  /* The defaults of the catalog leave the picture as it is, which would
   * look as if nothing had happened. */
  VEProjectSettings *film = self.document.project.settings;
  NSDictionary *values =
    [VEClip startingValuesOfEffect: effectID
                           inFrame: NSMakeSize(film.width, film.height)];
  [self changeClips: [self selectedClipsWithPicture]
              named: _(@"Add Effect")
           mutation: ^(VEClip *clip) {
             if (![self clip: clip hasEffectWithID: effectID])
               [clip addEffectWithID: effectID values: values file: path];
           }];
}

- (void)chooseFileForEffectWithID:(NSString *)effectID
{
  if ([effectID isEqualToString: @"clicks"])
    {
      [self addClickHighlights];
      return;
    }
  [self performSelector: @selector(runFilePanelForEffectWithID:)
             withObject: effectID
             afterDelay: 0.0];
}

/* The file with the clicks is the one beside the recording; no one has to
 * look for it. */
- (void)addClickHighlights
{
  VEProject *project = self.document.project;
  NSMutableArray<VEClip *> *recordings = [NSMutableArray array];
  for (VEClip *clip in [self selectedClipsWithPicture])
    if ([project eventsFileOfClip: clip] != nil)
      [recordings addObject: clip];
  if ([recordings count] == 0)
    {
      [VEErrorPanel presentMessage:
        _(@"This clip has no clicks to highlight.")
                       explanation:
        _(@"Clicks are known only for screen recordings that were made with "
          @"VideoEdit. They are in a file beside the recording whose name "
          @"ends in \".events\".")
                            detail: nil];
      return;
    }
  [self changeClips: recordings
              named: _(@"Add Effect")
           mutation: ^(VEClip *clip) {
             if (![self clip: clip hasEffectWithID: @"clicks"])
               [clip addEffectWithID: @"clicks" values: nil
                                file: [project eventsFileOfClip: clip]];
           }];
}

- (void)runFilePanelForEffectWithID:(NSString *)effectID
{
  if ([[self selectedClipsWithPicture] count] == 0)
    return;
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setTitle: _(@"Choose LUT")];
  [panel setCanChooseFiles: YES];
  [panel setCanChooseDirectories: NO];
  [panel setAllowsMultipleSelection: NO];
  [panel setAllowedFileTypes: [VEEffectCatalog lookupTableFileTypes]];
  if ([panel runModal] == NSOKButton && [panel URL] != nil)
    [self addEffectWithIDToSelectedClips: effectID file: [[panel URL] path]];
}

- (void)removeEffectWithIDFromSelectedClips:(NSString *)effectID
{
  [self changeClips: [self selectedClipsWithPicture]
              named: _(@"Remove Effect")
           mutation: ^(VEClip *clip) {
             for (NSUInteger i = [clip.effects count]; i > 0; i--)
               if ([[clip.effects[i - 1] effectID] isEqualToString: effectID])
                 [clip.effects removeObjectAtIndex: i - 1];
           }];
}

/* A look sets the effects it is made of; one look replaces another. */
- (void)addLookWithIDToSelectedClips:(NSString *)presetID
{
  if ([VEEffectCatalog presetForPresetID: presetID] == nil)
    [NSException raise: NSInvalidArgumentException
                format: @"There is no look %@", presetID];
  [self changeClips: [self selectedClipsWithPicture]
              named: _(@"Add Effect")
           mutation: ^(VEClip *clip) {
             for (VEEffect *effect in
                    [VEEffectCatalog effectsFromPresetID: presetID])
               {
                 NSUInteger place = [clip.effects count];
                 for (NSUInteger i = [clip.effects count]; i > 0; i--)
                   if ([[clip.effects[i - 1] effectID]
                         isEqualToString: effect.effectID])
                     {
                       place = i - 1;
                       [clip.effects removeObjectAtIndex: place];
                     }
                 [clip.effects insertObject: effect atIndex: place];
               }
           }];
}

- (void)removeEffectsFromSelectedClips
{
  [self changeClips: [self selectedClipsWithPicture]
              named: _(@"Remove Effects")
           mutation: ^(VEClip *clip) { [clip.effects removeAllObjects]; }];
}

#pragma mark - Transitions

/* The ends of the selected clips that have a transition, each boundary
 * between two clips once: @[ clip ID, @(edge) ]. */
- (NSArray<NSArray *> *)transitionEdgesOfSelectedClips
{
  VETimeline *timeline = self.document.project.timeline;
  NSArray<VEClip *> *selected = [[self timelineView] selectedClips];
  NSMutableArray<NSArray *> *edges = [NSMutableArray array];
  for (VEClip *clip in selected)
    {
      VEClip *before = [timeline clipBefore: clip];
      if ([timeline transitionBeforeClip: clip] != nil
          && ![selected containsObject: before])
        [edges addObject: @[ clip.uniqueID, @(VETransitionEdgeIn) ]];
      if (clip.transitionOut != nil)
        [edges addObject: @[ clip.uniqueID, @(VETransitionEdgeOut) ]];
    }
  return edges;
}

- (BOOL)selectedClipsHaveTransitions
{
  return [[self transitionEdgesOfSelectedClips] count] > 0;
}

- (void)removeTransitionsOfSelectedClips
{
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  for (NSArray *edge in [self transitionEdgesOfSelectedClips])
    {
      VERemoveTransitionCommand *part =
        [[VERemoveTransitionCommand alloc]
            initWithTimeline: self.document.project.timeline
                      clipID: edge[0]
                        edge: [edge[1] integerValue]];
      [parts addObject: part];
      [part release];
    }
  if ([parts count] == 0)
    return;
  VEGroupCommand *cmd =
    [[VEGroupCommand alloc] initWithName: _(@"Remove Transitions")
                                commands: parts];
  [self.document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

@end
