/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController+ClipSettings.h"

#import "TimelineController+Recording.h"
#import "VEClip+Frame.h"
#import "VEErrorPanel.h"
#import "VideoDocument.h"
#import "VETimelineView.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VEMediaAsset.h"
#import "VEAudioEffect.h"
#import "VEEffectCatalog.h"
#import "VEKeyframes.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEClipStateCommand.h"
#import "VESpeedDialog.h"
#import "VEDurationDialog.h"
#import "VEVoiceCache.h"

const double VEMinimumSpeed = 0.1;
const double VEMaximumSpeed = 20.0;
const double VEMenuFadeSeconds = 1.0;

/* Shortest and longest for a photo, a title or a freeze frame. */
static const double kMinimumDuration = 0.1;
static const double kMaximumDuration = 3600.0;
/* How long the music takes to go away at the end of the film. */
static const double kEndFadeSeconds = 2.0;
/* Lengths nearer than this are the same. */
static const double kSameLength = 1e-6;

/* The loudness clips are evened out to, the one broadcasts are mixed to. */
static const double kNormalLoudness = -23.0;

static void RemoveKeys(VEKeyframes *keys)
{
  for (NSNumber *time in [keys keyTimes])
    [keys removeValueAtTime: [time doubleValue]];
}

static void RemoveNormalize(VEClip *clip)
{
  for (NSUInteger i = [clip.audioEffects count]; i > 0; i--)
    if ([clip.audioEffects[i - 1] effectType] == VEAudioEffectTypeNormalize)
      [clip.audioEffects removeObjectAtIndex: i - 1];
}

/* What an effect chosen in the menu starts with. The defaults of the
 * catalog leave the picture as it is, which would look as if nothing had
 * happened. A shape mask shows with its defaults already, and what a
 * plugin starts with is its own affair. */
static NSDictionary *StartingValues(NSString *effectID, VEProjectSettings *film)
{
  NSDictionary *values = @{
    @"brightness": @{ @"level": @1.2 },
    @"contrast": @{ @"level": @1.2 },
    @"saturation": @{ @"level": @1.4 },
    @"exposure": @{ @"stops": @0.5 },
    @"temperature": @{ @"kelvin": @5000.0 },
    @"grade": @{ @"gain-r": @1.15, @"gain-g": @1.15, @"gain-b": @1.15 },
    @"opacity": @{ @"opacity": @0.7 },
    @"blur": @{ @"radius": @8.0 },
    @"sharpen": @{ @"amount": @1.5 },
    @"crop": @{ @"left": @10.0, @"top": @10.0,
                @"right": @10.0, @"bottom": @10.0 },
    @"resize": @{ @"width": @(film.width / 2.0),
                  @"height": @(film.height / 2.0) }
  };
  return values[effectID];
}

/* A look that is made of colors; a LUT is a file that can go with it. */
static BOOL IsLook(NSString *effectID)
{
  VEEffectDefinition *definition =
    [VEEffectCatalog definitionForEffectID: effectID];
  return definition.category == VEEffectCategoryLook && !definition.needsFile;
}

static BOOL HasEffect(VEClip *clip, NSString *effectID)
{
  for (VEEffect *effect in clip.effects)
    if ([effect.effectID isEqualToString: effectID])
      return YES;
  return NO;
}

@implementation TimelineController (ClipSettings)

#pragma mark - Which clips

- (NSArray<VEClip *> *)selectedClipsPassing:(BOOL (^)(VEClip *clip,
                                                      VEMediaAsset *asset))test
{
  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (VEClip *clip in [[self timelineView] selectedClips])
    if (test(clip, [self.document.project assetWithID: clip.assetID]))
      [clips addObject: clip];
  return clips;
}

- (NSArray<VEClip *> *)selectedClipsWithSpeed
{
  return [self selectedClipsPassing: ^BOOL(VEClip *clip, VEMediaAsset *asset) {
    return !clip.isTitleClip && !clip.isFrozen
           && asset.mediaType != VEMediaTypeImage;
  }];
}

- (NSArray<VEClip *> *)selectedClipsWithSound
{
  return [self selectedClipsPassing: ^BOOL(VEClip *clip, VEMediaAsset *asset) {
    return !clip.isTitleClip && !clip.isFrozen && asset.hasAudio;
  }];
}

- (NSArray<VEClip *> *)selectedClipsWithPicture
{
  return [self selectedClipsPassing: ^BOOL(VEClip *clip, VEMediaAsset *asset) {
    return clip.isTitleClip || asset.mediaType != VEMediaTypeAudio;
  }];
}

- (void)changeClips:(NSArray<VEClip *> *)clips
              named:(NSString *)name
           mutation:(void (^)(VEClip *clip))mutation
{
  if ([clips count] == 0)
    return;
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  for (VEClip *clip in clips)
    {
      VEClipStateCommand *part =
        [[VEClipStateCommand alloc]
            initWithTimeline: self.document.project.timeline
                      clipID: clip.uniqueID
                        name: name
                    mutation: mutation];
      [parts addObject: part];
      [part release];
    }
  VEGroupCommand *cmd = [[VEGroupCommand alloc] initWithName: name
                                                    commands: parts];
  [self.document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

#pragma mark - Speed

- (void)changeSpeedForSelectedClips:(double)speed
                         keepsPitch:(NSNumber *)keepsPitch
{
  if (!(speed >= VEMinimumSpeed && speed <= VEMaximumSpeed))
    [NSException raise: NSInvalidArgumentException
                format: @"A clip cannot play at %g times its speed", speed];
  [self changeClips: [self selectedClipsWithSpeed]
              named: _(@"Change Speed")
           mutation: ^(VEClip *clip) {
             clip.speed = speed;
             if (keepsPitch != nil)
               clip.keepsPitch = [keepsPitch boolValue];
             /* A speed that changes on the way would win over this one. */
             [clip.speedKeyframes removeAllObjects];
           }];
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
                            minimumSpeed: VEMinimumSpeed
                            maximumSpeed: VEMaximumSpeed
                                     fps: self.document.project.settings.fps];
  if ([dialog runModal])
    [self setSpeedForSelectedClips: dialog.speed
                        keepsPitch: dialog.keepsPitch];
  [dialog release];
}

#pragma mark - Length

- (NSArray<VEClip *> *)selectedClipsWithoutSpeed
{
  return [self selectedClipsPassing: ^BOOL(VEClip *clip, VEMediaAsset *asset) {
    return clip.isTitleClip || clip.isFrozen
           || asset.mediaType == VEMediaTypeImage;
  }];
}

- (double)endOfClip:(VEClip *)clip withDuration:(double)seconds
{
  double media = [self.document.project
                   assetWithID: clip.assetID].durationSeconds;
  return MIN(clip.timelineStart + seconds,
             [clip latestEndWithMediaLength: media]);
}

- (NSArray<VEClip *> *)clips:(NSArray<VEClip *> *)clips
             withoutDuration:(double)seconds
{
  NSMutableArray<VEClip *> *different = [NSMutableArray array];
  for (VEClip *clip in clips)
    if (fabs([self endOfClip: clip withDuration: seconds]
             - clip.timelineEnd) > kSameLength)
      [different addObject: clip];
  return different;
}

- (void)setDuration:(double)seconds
           forClips:(NSArray<VEClip *> *)clips
              named:(NSString *)name
{
  [self changeClips: [self clips: clips withoutDuration: seconds]
              named: name
           mutation: ^(VEClip *clip) {
             [clip setTimelineEndTime: [self endOfClip: clip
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
                                      minimum: kMinimumDuration
                                      maximum: kMaximumDuration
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
  return [self selectedClipsPassing: ^BOOL(VEClip *clip, VEMediaAsset *asset) {
    return asset.mediaType == VEMediaTypeAudio
           && [timeline trackContainingClipID: clip.uniqueID].kind
                != VETrackKindMain
           && clip.timelineStart < end - kMinimumDuration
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
             clip.volume = volume;
             clip.muted = NO;
             /* Volumes keyed over time would win over this one. */
             RemoveKeys(clip.volumeKeyframes);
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
             VEAudioEffect *effect =
               [VEAudioEffect audioEffectWithType: VEAudioEffectTypeNormalize
                                           params: @{ @"target":
                                                        @(kNormalLoudness) }];
             [clip.audioEffects addObject: effect];
             [effect release];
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
             clip.volume = 1.0;
             clip.audioGain = 1.0;
             clip.muted = NO;
             clip.fadeInSeconds = 0.0;
             clip.fadeOutSeconds = 0.0;
             RemoveKeys(clip.volumeKeyframes);
             RemoveNormalize(clip);
           }];
}

#pragma mark - Rotate and flip

- (void)rotateSelectedClipsBy:(double)degrees
{
  [self changeClips: [self selectedClipsWithPicture]
              named: _(@"Rotate")
           mutation: ^(VEClip *clip) {
             double turned = fmod(clip.rotationDegrees + degrees, 360.0);
             clip.rotationDegrees = turned < 0.0 ? turned + 360.0 : turned;
           }];
}

- (BOOL)clipHasOtherShape:(VEClip *)clip
{
  VEProject *project = self.document.project;
  VEMediaAsset *asset = [project assetWithID: clip.assetID];
  return asset.width > 0 && asset.height > 0
    && ![VEClip pictureOfSize: NSMakeSize(asset.width, asset.height)
              hasShapeOfFrame: NSMakeSize(project.settings.width,
                                          project.settings.height)];
}

- (NSArray<VEClip *> *)selectedClipsOfOtherShape
{
  return [self selectedClipsPassing: ^BOOL(VEClip *clip, VEMediaAsset *asset) {
    return [self clipHasOtherShape: clip];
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
  return HasEffect(clip, effectID);
}

- (void)addEffectWithIDToSelectedClips:(NSString *)effectID
                                  file:(NSString *)path
{
  if (![VEEffectCatalog containsEffectWithID: effectID])
    [NSException raise: NSInvalidArgumentException
                format: @"There is no effect %@", effectID];
  NSDictionary *values = StartingValues(effectID,
                                        self.document.project.settings);
  [self changeClips: [self selectedClipsWithPicture]
              named: _(@"Add Effect")
           mutation: ^(VEClip *clip) {
             if (HasEffect(clip, effectID))
               return;
             VEEffect *effect = [VEEffectCatalog freshEffectWithID: effectID];
             if (values != nil)
               {
                 NSMutableDictionary *params =
                   [NSMutableDictionary dictionaryWithDictionary: effect.params];
                 [params addEntriesFromDictionary: values];
                 effect.params = params;
               }
             if (path != nil)
               effect.filePath = path;
             /* One look takes the place of another. */
             if (IsLook(effectID))
               for (NSUInteger i = 0; i < [clip.effects count]; i++)
                 if (IsLook(clip.effects[i].effectID))
                   {
                     [clip.effects replaceObjectAtIndex: i
                                             withObject: effect];
                     [effect release];
                     return;
                   }
             [clip.effects addObject: effect];
             [effect release];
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
  NSMutableArray<VEClip *> *recordings = [NSMutableArray array];
  for (VEClip *clip in [self selectedClipsWithPicture])
    if ([self eventsFileOfClip: clip] != nil)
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
             if (HasEffect(clip, @"clicks"))
               return;
             VEEffect *effect = [VEEffectCatalog freshEffectWithID: @"clicks"];
             effect.filePath = [self eventsFileOfClip: clip];
             [clip.effects addObject: effect];
             [effect release];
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
