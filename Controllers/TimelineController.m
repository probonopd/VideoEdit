/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController.h"
#import "TimelineController+Range.h"
#import "TimelineController+Adding.h"
#import "TimelineController+ClipSettings.h"

#import "VideoDocument.h"
#import "VETimelineView.h"
#import "VEWaveformStore.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VETimelineMarker.h"
#import "VETextPrompt.h"
#import "VEMediaAsset.h"
#import "VEAssetCommands.h"
#import "VEAddSoundCommand.h"
#import "InspectorController.h"
#import "ViewerController.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEClipStateCommand.h"
#import "VEMulticamCommands.h"
#import "VETrackStateCommand.h"
#import "VEClipMenu.h"
#import "MainWindowController.h"
#import "MediaLibraryController.h"
#import "VEMLTEngine.h"
#import "VEEffect.h"
#import "VEAudioSync.h"
#import "VETimelinePasteboard.h"
#import "VEMediaEngine.h"
#import "TitlePanel.h"
#import "VESubtitle.h"
#import "VESubtitlePanel.h"
#import "TransitionPicker.h"

@interface TimelineController () <VETimelineViewDelegate, TitlePanelDelegate, TransitionPickerDelegate>
@end

@implementation TimelineController
{
  VETimelineView *_timelineView;
}

@synthesize document = _document;

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _waveformStore = [[VEWaveformStore alloc] init];
    }
  return self;
}

- (void)dealloc
{
  _timelineView.delegate = nil;
  [_waveformStore release];
  [_transitionPlaces release];
  [_trimClipID release];
  [_trimProject release];
  [super dealloc];
}

/* The picker and the subtitles outlive the project they were opened for. */
- (void)setDocument:(VideoDocument *)document
{
  if (document == nil)
    [[VESubtitlePanel sharedPanel] forgetDocument: _document];
  _document = document;
  TransitionPicker *picker = [TransitionPicker sharedPicker];
  if (document == nil && picker.delegate == self)
    {
      picker.delegate = nil;
      [picker close];
    }
}

- (void)setTimelineView:(VETimelineView *)view
{
  if (_timelineView == view)
    return;
  _timelineView = view;
  _timelineView.delegate = self;
  _timelineView.waveformStore = _waveformStore;
}

- (VETimelineView *)timelineView
{
  return _timelineView;
}

- (void)setPlayheadTime:(double)seconds
{
  [self timelineView].playheadTime = seconds;
}

- (double)playheadTime
{
  return [self timelineView].playheadTime;
}

- (void)syncEngineWithTimeline
{
  /* A film that got shorter takes the playhead along to its new end; the
   * timeline view allows none beyond it. */
  double before = [self playheadTime];
  [self setPlayheadTime: before];
  BOOL moved = [self playheadTime] < before;
  VEMediaEngine *engine = _document.engine;
  if (engine == nil)
    return;
  NSError *error = nil;
  [engine synchronizeWithProject: _document.project error: &error];
  if (error != nil)
    NSLog(@"TimelineController: engine sync failed: %@", error.localizedDescription);
  /* The engine holds the film now and no longer the media the viewer was
   * showing, so the viewer goes along. */
  ViewerController *viewer = _document.viewerController;
  if (moved || [viewer showsAsset])
    [viewer showTimelineAtTime: [self playheadTime]];
  else
    [viewer timelineDidChange];
  [self timelineView].missingFiles = [self missingFiles];
  [[self timelineView] reloadSubtitles];
}

/* The clips that the engine shows a placeholder for or without one of
 * their effects, and the file that would be needed. */
- (NSDictionary<NSString *, NSString *> *)missingFiles
{
  if (![_document.engine respondsToSelector: @selector(clipIDsWithoutMedia)])
    return nil;
  NSMutableDictionary<NSString *, NSString *> *files =
    [NSMutableDictionary dictionary];
  NSFileManager *manager = [NSFileManager defaultManager];
  for (NSString *clipID in [(VEMLTEngine *)_document.engine
                             clipIDsWithoutMedia])
    {
      VEClip *clip = [_document.project.timeline clipWithID: clipID];
      NSString *file =
        [_document.project assetWithID: clip.assetID].fileURL.path;
      if (file == nil || [manager isReadableFileAtPath: file])
        for (VEEffect *effect in clip.effects)
          if (effect.filePath != nil
              && ![manager isReadableFileAtPath: effect.filePath])
            file = effect.filePath;
      files[clipID] = file ?: _(@"unknown media");
    }
  return files;
}

#pragma mark - Command helpers

- (void)handleUndo:(id)sender
{
  [_document.commandStack undo];
  [self refreshAfterModelChange: sender];
}

- (void)handleRedo:(id)sender
{
  [_document.commandStack redo];
  [self refreshAfterModelChange: sender];
}

/* A command, undo or redo can change any clip, move the storyline clips
 * that follow a transition or make track rows appear or disappear, so the
 * timeline view is reloaded along with the engine. */
- (void)refreshAfterModelChange:(id)sender
{
  (void)sender;
  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
  VESubtitlePanel *subtitles = [VESubtitlePanel sharedPanel];
  if (subtitles.document == _document)
    [subtitles reload];
  /* The inspector shows values the change may have altered. It is rebuilt
   * only after the control that caused the change has finished its action,
   * because rebuilding removes that control. */
  [self performSelector: @selector(timelineViewDidChangeSelection:)
             withObject: nil
             afterDelay: 0.0];
}

#pragma mark - Tracks

- (void)addTrackOfKind:(VETrackKind)kind
{
  VETimeline *timeline = _document.project.timeline;
  VEAddTrackCommand *cmd =
    [[VEAddTrackCommand alloc] initWithTimeline: timeline
                                           kind: kind
                                      mediaType: kind == VETrackKindMusic
                                                   ? VETrackMediaTypeAudio
                                                   : VETrackMediaTypeVideo];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  /* The new, still empty row is what the user fills or removes next. */
  [self timelineView].currentTrack = [timeline.tracks lastObject];
  [self refreshAfterModelChange: self];
}

- (BOOL)canRemoveTrackWithID:(NSString *)trackID
{
  VETimeline *timeline = _document.project.timeline;
  return [timeline canRemoveTrack: [timeline trackWithID: trackID]];
}

- (void)removeTrackWithID:(NSString *)trackID
{
  VERemoveTrackCommand *cmd =
    [[VERemoveTrackCommand alloc] initWithTimeline: _document.project.timeline
                                           trackID: trackID];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

/* Titles make no sound; a title track set to solo would silence the film
 * without anything to be seen of it. */
- (void)changeAllTracksNamed:(NSString *)name
                    mutation:(void (^)(VETrack *track))mutation
{
  VETimeline *timeline = _document.project.timeline;
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  for (VETrack *track in timeline.tracks)
    {
      if (track.kind == VETrackKindTitles)
        continue;
      VETrackStateCommand *part =
        [[VETrackStateCommand alloc] initWithTimeline: timeline
                                              trackID: track.uniqueID
                                                 name: name
                                             mutation: mutation];
      [parts addObject: [part autorelease]];
    }
  VEGroupCommand *cmd = [[VEGroupCommand alloc] initWithName: name
                                                    commands: parts];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

- (void)toggleMuteOfAllTracks
{
  BOOL mute = NO;
  for (VETrack *track in _document.project.timeline.tracks)
    if (track.kind != VETrackKindTitles && !track.muted)
      mute = YES;
  [self changeAllTracksNamed: mute ? _(@"Mute All") : _(@"Unmute")
                    mutation: ^(VETrack *track) {
                      track.muted = mute;
                      track.soloed = NO;
                    }];
}

- (void)toggleSoloOfAllTracks
{
  BOOL solo = NO;
  for (VETrack *track in _document.project.timeline.tracks)
    if (track.kind != VETrackKindTitles && !track.soloed)
      solo = YES;
  [self changeAllTracksNamed: _(@"Solo All")
                    mutation: ^(VETrack *track) {
                      track.soloed = solo;
                      track.muted = NO;
                    }];
}

#pragma mark - VETimelineViewDelegate

- (NSMenu *)menuForClipsInTimelineView:(id)view
{
  (void)view;
  return [VEClipMenu contextMenuWithTarget: _document.mainWindowController];
}

- (NSMenu *)speedMenuForTimelineView:(id)view
{
  (void)view;
  return [VEClipMenu speedMenuWithTarget: _document.mainWindowController];
}

- (void)timelineViewDidChangeSelection:(id)view
{
  (void)view;
  if (_document.inspectorController == nil)
    return;
  NSArray<VEClip *> *clips = [[self timelineView] selectedClips];
  if ([clips count] == 1)
    [_document.inspectorController showForClip: clips.firstObject];
  else if ([clips count] > 1)
    [_document.inspectorController showForClips: clips];
  else
    [_document.inspectorController clearSelection];
}

- (void)timelineViewDidChangePlayhead:(id)view
{
  (void)view;
  if (_document.viewerController != nil)
    [_document.viewerController showTimelineAtTime: [self timelineView].playheadTime];
}

- (void)toggleTimelinePlayback:(id)sender
{
  (void)sender;
  ViewerController *viewer = _document.viewerController;
  if (![viewer isPlaying])
    [self syncEngineWithTimeline];
  [viewer togglePlayPause: nil];
}

- (void)timelineViewDidRequestTogglePlayback:(id)view
{
  (void)view;
  [self toggleTimelinePlayback: nil];
}

- (void)timelineViewDidZoom:(id)view
{
  (void)view;
}

- (void)timelineViewDidChangeSnapping:(id)view
{
  (void)view;
}

/* Mute and solo are saved with the project, so they are changes to undo
 * and to save like any other. */
- (void)timelineView:(id)view
         requestMute:(BOOL)mute
       ofTrackWithID:(NSString *)trackID
{
  (void)view;
  [self changeTrackWithID: trackID
                    named: mute ? _(@"Mute") : _(@"Unmute")
                 mutation: ^(VETrack *track) { track.muted = mute; }];
}

- (void)timelineView:(id)view
         requestSolo:(BOOL)solo
       ofTrackWithID:(NSString *)trackID
{
  (void)view;
  [self changeTrackWithID: trackID
                    named: _(@"Solo")
                 mutation: ^(VETrack *track) { track.soloed = solo; }];
}

- (void)changeTrackWithID:(NSString *)trackID
                    named:(NSString *)name
                 mutation:(void (^)(VETrack *track))mutation
{
  VETrackStateCommand *cmd =
    [[VETrackStateCommand alloc]
        initWithTimeline: _document.project.timeline
                 trackID: trackID
                    name: name
                mutation: mutation];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

- (void)timelineViewDidRequestUndo:(id)view
{
  (void)view;
  [self handleUndo: nil];
}

- (void)timelineViewDidRequestRedo:(id)view
{
  (void)view;
  [self handleRedo: nil];
}

- (void)timelineViewDidRequestZoomToFit:(id)view
{
  (void)view;
  [[self timelineView] zoomToFitAll];
}

/* The colour a clip is labelled with is part of the project, so it is
 * set through the stack like every other change. */
- (void)setLabelColorHex:(NSString *)hex onSelectedClips:(BOOL)selectedOnly
{
  VETimeline *timeline = _document.project.timeline;
  NSArray<NSString *> *selection = [[self timelineView] selectedClipIDs];
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  for (VEClip *clip in [timeline allClips])
    {
      if (selectedOnly && ![selection containsObject: clip.uniqueID])
        continue;
      VEClipStateCommand *part =
        [[VEClipStateCommand alloc]
            initWithTimeline: timeline
                      clipID: clip.uniqueID
                        name: _(@"Label Color")
                    mutation: ^(VEClip *target) {
                      target.colorLabelHex = hex;
                    }];
      [parts addObject: [part autorelease]];
    }
  if ([parts count] == 0)
    return;

  VEGroupCommand *cmd = [[VEGroupCommand alloc] initWithName: _(@"Label Color")
                                                    commands: parts];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

- (void)timelineViewDidRequestNextEdit:(id)view
{
  (void)view;
  [self goToNextEdit: nil];
}

- (void)timelineViewDidRequestPreviousEdit:(id)view
{
  (void)view;
  [self goToPreviousEdit: nil];
}

/* The selected clips the playhead is inside of; without one, the clip on the
 * storyline, which is the one the viewer shows. */
- (NSArray<VEClip *> *)clipsToSplit
{
  double time = [self playheadTime];
  NSMutableArray<VEClip *> *hit = [NSMutableArray array];
  for (VEClip *clip in [[self timelineView] selectedClips])
    if (time > clip.timelineStart && time < clip.timelineEnd)
      [hit addObject: clip];
  if ([hit count] == 0)
    for (VEClip *clip in _document.project.timeline.mainTrack.clips)
      if (time > clip.timelineStart && time < clip.timelineEnd)
        [hit addObject: clip];
  return hit;
}

- (void)timelineViewDidRequestSplitAtPlayhead:(id)view
{
  (void)view;
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  for (VEClip *clip in [self clipsToSplit])
    {
      VESplitClipCommand *part =
        [[VESplitClipCommand alloc] initWithTimeline: _document.project.timeline
                                              clipID: clip.uniqueID
                                              atTime: [self playheadTime]];
      [parts addObject: [part autorelease]];
    }
  if ([parts count] == 0)
    return;
  VEGroupCommand *cmd = [[VEGroupCommand alloc] initWithName: _(@"Split Clip")
                                                    commands: parts];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

/* The length other editors give a freeze frame too. */
static const double kFreezeFrameSeconds = 2.0;

/* The film shows the main storyline where nothing lies above it; a
 * title is still already. */
- (VEClip *)freezableClipAtPlayhead
{
  double time = [self timelineView].playheadTime;
  for (VEClip *clip in _document.project.timeline.mainTrack.clips)
    if (time >= clip.timelineStart && time < clip.timelineEnd)
      return clip.isTitleClip ? nil : clip;
  return nil;
}

- (BOOL)canAddFreezeFrameAtPlayhead
{
  return [self freezableClipAtPlayhead] != nil;
}

- (void)addFreezeFrameAtPlayhead
{
  VEClip *clip = [self freezableClipAtPlayhead];
  if (clip == nil)
    return;
  double time = [self timelineView].playheadTime;
  VETimeline *timeline = _document.project.timeline;
  VEClip *still = [clip freezeFrameClipAtTimelineTime: time
                                             duration: kFreezeFrameSeconds];

  NSMutableArray<VECommand *> *steps = [NSMutableArray array];
  if (time > clip.timelineStart)
    {
      VESplitClipCommand *split =
        [[VESplitClipCommand alloc] initWithTimeline: timeline
                                              clipID: clip.uniqueID
                                              atTime: time];
      [steps addObject: split];
      [split release];
    }
  VEAddClipsCommand *insert =
    [[VEAddClipsCommand alloc] initWithTimeline: timeline
                                          clips: @[ still ]
                                   insertAtTime: time];
  [steps addObject: insert];
  [insert release];

  VEGroupCommand *cmd = [[VEGroupCommand alloc] initWithName: _(@"Add Freeze Frame")
                                                    commands: steps];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

- (void)timelineViewDidRequestDeleteSelected:(id)view
{
  (void)view;
  NSArray<NSString *> *selectedIDs = [self timelineView].selectedClipIDs;
  if ([self timelineView].selectedSubtitleID != nil)
    {
      [self removeSelectedSubtitle];
      return;
    }
  if ([selectedIDs count] == 0)
    return;

  VERemoveClipsCommand *cmd =
    [[VERemoveClipsCommand alloc] initWithTimeline: _document.project.timeline
                                           clipIDs: selectedIDs];
  [_document.commandStack executeCommand: cmd];
  [cmd release];

  [[self timelineView] deselectAll];
  [self refreshAfterModelChange: self];
}

- (void)removeSelectedSubtitle
{
  NSString *subtitleID = [self timelineView].selectedSubtitleID;
  NSMutableArray *kept = [NSMutableArray array];
  for (VESubtitle *subtitle in _document.project.subtitles)
    if (![subtitle.uniqueID isEqualToString: subtitleID])
      [kept addObject: subtitle];
  VESetSubtitlesCommand *cmd =
    [[VESetSubtitlesCommand alloc] initWithProject: _document.project
                                         subtitles: kept
                                              name: _(@"Remove Subtitle")];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

- (void)timelineView:(id)view
    didSelectSubtitleWithID:(NSString *)subtitleID
                      opens:(BOOL)opens
{
  (void)view;
  VESubtitlePanel *panel = [VESubtitlePanel sharedPanel];
  if (opens)
    [panel showForDocument: _document];
  if (panel.document == _document)
    [panel selectSubtitleWithID: subtitleID];
}

- (void)timelineViewDidRequestRippleDeleteSelected:(id)view
{
  (void)view;
  NSArray<NSString *> *selectedIDs = [self timelineView].selectedClipIDs;
  if ([selectedIDs count] != 1)
    return;

  NSString *clipID = selectedIDs.firstObject;
  VEClip *clip = [_document.project.timeline clipWithID:clipID];
  if (clip == nil)
    return;

  VETrack *track = nil;
  for (VETrack *t in _document.project.timeline.tracks)
    {
      if ([[t clips] containsObject:clip])
        {
          track = t;
          break;
        }
    }
  if (track == nil || track.kind != VETrackKindMain)
    return;

  VERippleDeleteCommand *cmd =
    [[VERippleDeleteCommand alloc] initWithTimeline: _document.project.timeline
                                            clipID: clipID];
  [_document.commandStack executeCommand: cmd];
  [cmd release];

  [[self timelineView] deselectAll];
  [self refreshAfterModelChange: self];
}

- (void)timelineViewDidRequestDuplicateSelected:(id)view
{
  (void)view;
  NSArray<NSString *> *selectedIDs = [self timelineView].selectedClipIDs;
  if ([selectedIDs count] == 0)
    return;

  VEDuplicateClipsCommand *cmd =
    [[VEDuplicateClipsCommand alloc] initWithTimeline: _document.project.timeline
                                              clipIDs: selectedIDs];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

- (void)timelineViewDidRequestCopySelected:(id)view
{
  (void)view;
  NSArray<VEClip *> *clips = [[self timelineView] selectedClips];
  if ([clips count] == 0)
    return;
  [VETimelinePasteboard copyClips: clips fromProject: _document.project];
}

- (void)cutSelectedClips
{
  [self timelineViewDidRequestCopySelected: nil];
  [self timelineViewDidRequestDeleteSelected: nil];
}

- (void)timelineViewDidRequestCutSelected:(id)view
{
  (void)view;
  [self cutSelectedClips];
}

/* Where a clip that has no track of its own yet belongs; its media may be
 * among what is only being added with it. */
- (VETrackKind)trackKindForNewClip:(VEClip *)clip
                         newAssets:(NSArray<VEMediaAsset *> *)newAssets
{
  if (clip.isTitleClip)
    return VETrackKindTitles;
  VEMediaAsset *asset = [_document.project assetWithID: clip.assetID];
  for (VEMediaAsset *added in newAssets)
    if ([added.uniqueID isEqualToString: clip.assetID])
      asset = added;
  return asset.mediaType == VEMediaTypeAudio ? VETrackKindMusic
                                             : VETrackKindMain;
}

/* Pictures go into the storyline, titles and music onto their own tracks.
 * Clips from another project bring their media, in the same undo step. */
- (void)timelineViewDidRequestPaste:(id)view
{
  (void)view;
  NSArray<VEMediaAsset *> *newAssets = nil;
  NSArray<VEClip *> *clips =
    [VETimelinePasteboard clipsForProject: _document.project
                                newAssets: &newAssets];
  VETimeline *timeline = _document.project.timeline;
  double time = [self playheadTime];
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  if ([clips count] > 0 && [newAssets count] > 0)
    [parts addObject: [[[VEAddAssetsCommand alloc]
                         initWithProject: _document.project
                                  assets: newAssets] autorelease]];
  for (NSNumber *kind in @[ @(VETrackKindMain), @(VETrackKindTitles),
                            @(VETrackKindMusic) ])
    {
      VETrackKind wanted = [kind integerValue];
      NSMutableArray<VEClip *> *group = [NSMutableArray array];
      for (VEClip *clip in clips)
        if ([self trackKindForNewClip: clip newAssets: newAssets] == wanted)
          [group addObject: clip];
      if ([group count] == 0)
        continue;
      VECommand *part = wanted == VETrackKindMain
        ? [[VEAddClipsCommand alloc] initWithTimeline: timeline
                                                clips: group
                                         insertAtTime: time]
        : [[VEAddSoundCommand alloc] initWithTimeline: timeline
                                                clips: group
                                     preferredTrackID: nil
                                               atTime: time
                                                 name: _(@"Paste")];
      if (wanted != VETrackKindMain)
        ((VEAddSoundCommand *)part).trackKind = wanted;
      [parts addObject: [part autorelease]];
    }
  if ([parts count] == 0)
    return;
  VEGroupCommand *cmd = [[VEGroupCommand alloc] initWithName: _(@"Paste")
                                                    commands: parts];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

- (void)timelineViewDidRequestSelectAll:(id)view
{
  (void)view;
  [[self timelineView] selectAllClips];
}

- (void)timelineView:(id)view
    requestMoveClipWithID:(NSString *)clipID
          andClipsWithIDs:(NSArray<NSString *> *)companionIDs
            toTrackWithID:(NSString *)trackID
                   atTime:(double)time
{
  (void)view;
  VEMoveClipCommand *cmd =
    [[VEMoveClipCommand alloc] initWithTimeline: _document.project.timeline
                                        clipID: clipID
                                 toTrackWithID: trackID
                                        atTime: time];
  cmd.companionIDs = companionIDs;
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

- (void)timelineView:(id)view
       requestTrimClipWithID:(NSString *)clipID
                        edge:(VETrimEdge)edge
                       toTime:(double)time
{
  (void)view;
  VETrimClipCommand *cmd =
    [[VETrimClipCommand alloc] initWithTimeline: _document.project.timeline
                                        clipID: clipID
                                          edge: edge
                               toBoundaryTime: time];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

- (void)timelineView:(id)view
    requestInsertOfAssetsWithIDs:(NSArray<NSString *> *)assetIDs
                          atTime:(double)time
                   onTrackWithID:(NSString *)trackID
{
  (void)view;
  NSMutableArray<VEMediaAsset *> *assets = [NSMutableArray array];
  for (NSString *assetID in assetIDs)
    {
      VEMediaAsset *asset = [_document.project assetWithID: assetID];
      if (asset != nil)
        [assets addObject: asset];
    }
  [self placeAssets: assets atTime: time onTrackWithID: trackID];
}

- (void)timelineView:(id)view
    requestInsertOfFiles:(NSArray<NSURL *> *)files
                  atTime:(double)time
           onTrackWithID:(NSString *)trackID
{
  (void)view;
  [_document.mediaLibraryController importFiles: files
    thenPlace: ^(NSArray<VEMediaAsset *> *assets)
    {
      [self placeAssets: assets atTime: time onTrackWithID: trackID];
    }];
}

/* Media dropped at a place in the film. */
- (void)placeAssets:(NSArray<VEMediaAsset *> *)dropped
             atTime:(double)time
      onTrackWithID:(NSString *)trackID
{
  VETimeline *timeline = _document.project.timeline;
  BOOL onSoundTrack = [timeline trackWithID: trackID].kind == VETrackKindMusic;
  NSMutableArray<VEMediaAsset *> *assets = [NSMutableArray array];
  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (VEMediaAsset *asset in dropped)
    {
      /* Nothing of a silent film or a photo belongs on a sound track. */
      BOOL silent = asset.mediaType != VEMediaTypeAudio && !asset.hasAudio;
      if (onSoundTrack && silent)
        continue;
      [assets addObject: asset];
      [clips addObject: [self clipForAsset: asset]];
    }
  if ([clips count] == 0)
    {
      NSBeep();
      /* What was read for it is worth keeping. */
      [_document.mediaLibraryController addImportedAssets:
        [self assetsNewToLibrary: dropped]];
      return;
    }

  /* The track may be gone after a long import. */
  if ([timeline trackWithID: trackID] == nil
      || [trackID isEqualToString: timeline.mainTrack.uniqueID])
    {
      [self setPlayheadTime: time];
      [self addAssets: assets placement: VEAddWhereDropped];
      return;
    }
  /* Sound among the pictures goes under the film all the same. */
  NSMutableArray<VEClip *> *sounds = [NSMutableArray array];
  NSMutableArray<VEClip *> *pictures = [NSMutableArray array];
  for (NSUInteger i = 0; i < [assets count]; i++)
    [(onSoundTrack || assets[i].mediaType == VEMediaTypeAudio
       ? sounds : pictures) addObject: clips[i]];
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  [parts addObjectsFromArray: [self commandsToImport: dropped]];
  if ([sounds count] > 0)
    [parts addObject: [[[VEAddSoundCommand alloc]
      initWithTimeline: timeline clips: sounds
      preferredTrackID: onSoundTrack ? trackID : nil
                atTime: time name: _(@"Add to Film")] autorelease]];
  if ([pictures count] > 0)
    [parts addObject: [[[VEAddClipsCommand alloc]
      initWithTimeline: timeline clips: pictures
         onTrackWithID: trackID atTime: time] autorelease]];
  VEGroupCommand *cmd = [[VEGroupCommand alloc] initWithName: _(@"Add to Film")
                                                    commands: parts];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
  if ([sounds count] > 0)
    [[self timelineView] revealTrackOfClipWithID:
      [[sounds firstObject] uniqueID]];
}

- (void)chooseTransitionForClipWithID:(NSString *)clipID
                                 edge:(VETransitionEdge)edge
{
  VETimeline *timeline = _document.project.timeline;
  VEClip *clip = [timeline clipWithID: clipID];
  if (clip == nil)
    return;
  [self showTransitionPickerForPlaces: @[ [self placeAtEdge: edge
                                                     ofClip: clip] ]];
}

- (void)chooseTransition
{
  NSArray<NSArray *> *places = [self placesForNewTransition];
  if ([places count] == 0)
    NSBeep();
  else
    [self showTransitionPickerForPlaces: places];
}

- (void)showTransitionPickerForPlaces:(NSArray<NSArray *> *)places
{
  [_transitionPlaces release];
  _transitionPlaces = [places copy];
  TransitionPicker *picker = [TransitionPicker sharedPicker];
  picker.delegate = self;
  picker.placeDescription = [self descriptionOfPlaces: places];
  picker.numberOfCuts = [[self cutsOfStoryline] count];
  [picker showTransitionPicker];
}

#pragma mark - Title editing from timeline

- (void)timelineView:(id)view
    didDoubleClickTitleClipWithID:(NSString *)clipID
{
  (void)view;
  [self showTitleEditorForClipWithID: clipID];
}

- (void)showTitleEditorForClipWithID:(NSString *)clipID
{
  VEClip *clip = [_document.project.timeline clipWithID: clipID];
  if (clip == nil || ![clip isTitleClip])
    return;

  TitlePanel *panel = [TitlePanel sharedPanel];
  panel.delegate = self;
  VEProjectSettings *settings = _document.project.settings;
  panel.frameSize = NSMakeSize(settings.width, settings.height);
  [panel showTitlePanelForClip: clip];
}

#pragma mark - TitlePanelDelegate

- (NSImage *)titlePanel:(TitlePanel *)panel filmWithoutTitleClip:(VEClip *)clip
{
  double time = [self playheadTime];
  if (clip == nil)
    return time < [_document.engine duration]
      ? [_document.engine renderFrameAtTime: time] : nil;

  if (time < clip.timelineStart || time >= clip.timelineEnd)
    time = (clip.timelineStart + clip.timelineEnd) / 2.0;
  /* The engine of the document shows the old title. A second one gets a
   * copy of the film without it. */
  VEProject *film = [[VEProject projectWithPlist:
    [_document.project plistRepresentation]] autorelease];
  for (VETrack *track in film.timeline.tracks)
    [track removeClip: [film.timeline clipWithID: clip.uniqueID]];
  VEMLTEngine *engine = [[[VEMLTEngine alloc] init] autorelease];
  [engine setPreviewSize: panel.frameSize];
  if (![engine synchronizeWithProject: film error: NULL]
      || time >= [engine duration])
    return nil;
  return [engine renderFrameAtTime: time];
}

/* Over the film at the playhead, on the title track: a title appended to
 * the storyline would lengthen the film and play on its own. */
- (void)titlePanelDidCreateTitleClip:(VEClip *)clip
{
  if (clip == nil)
    return;

  double start = [self playheadTime];
  VEAddSoundCommand *cmd =
    [[VEAddSoundCommand alloc] initWithTimeline: _document.project.timeline
                                          clips: @[ clip ]
                               preferredTrackID: nil
                                         atTime: start
                                           name: _(@"Add Title")];
  cmd.trackKind = VETrackKindTitles;
  [_document.commandStack executeCommand: cmd];
  [cmd release];

  /* At its first frame a title that fades in cannot be seen yet. */
  double fps = _document.project.settings.fps;
  double fade = [clip.titlePayload[VETitleFadeInSecondsKey] doubleValue];
  [self setPlayheadTime: start + ceil(fade * fps) / fps];
  [self timelineView].selectedClipIDs = @[ clip.uniqueID ];
  [self refreshAfterModelChange: self];
  [[self timelineView] revealTrackOfClipWithID: clip.uniqueID];
  [_document.viewerController showTimelineAtTime: [self playheadTime]];
}

- (void)titlePanelDidUpdateTitleClip:(VEClip *)clip
                         withPayload:(NSDictionary *)payload
                              motion:(VEAutoMotionPreset)motion
{
  if (clip == nil || payload == nil)
    return;
  VEClipStateCommand *cmd =
    [[VEClipStateCommand alloc]
        initWithTimeline: _document.project.timeline
                  clipID: clip.uniqueID
                    name: _(@"Edit Title")
                mutation: ^(VEClip *target) {
                  target.titlePayload = payload;
                  target.autoMotionPreset = motion;
                }];
  [_document.commandStack executeCommand: cmd];
  [cmd release];

  [self refreshAfterModelChange: self];
  [_document.viewerController showTimelineAtTime: [self playheadTime]];
}

#pragma mark - Markers

- (void)addMarkerAtPlayhead:(id)sender
{
  (void)sender;
  [self addMarkerAtTime: [self playheadTime] label: @""];
}

- (void)addMarkerAtTime:(double)time label:(NSString *)label
{
  VEAddMarkerCommand *cmd =
    [[VEAddMarkerCommand alloc] initWithTimeline: _document.project.timeline
                                            time: time
                                           label: label];
  [_document.commandStack executeCommand: cmd];
  [self timelineView].selectedMarkerID = [cmd markerID];
  [cmd release];
  [self refreshAfterModelChange: self];
}

/* The marker is made once its name is known, so that one undo takes it
 * back. */
- (void)timelineView:(id)view requestAddMarkerAtTime:(double)time
{
  (void)view;
  [self performSelector: @selector(promptForNewMarkerAtTime:)
             withObject: @(time)
             afterDelay: 0.0];
}

- (void)promptForNewMarkerAtTime:(NSNumber *)time
{
  if (_document == nil)
    return;
  NSString *label = [VETextPrompt runWithTitle: _(@"Marker")
                                         label: _(@"Name:")
                                          text: @""
                                       toolTip:
    _(@"The name in the timeline; markers with names become chapters of the "
      @"exported film")];
  if (label != nil)
    [self addMarkerAtTime: [time doubleValue] label: label];
}

/* Asks for the name in a panel, as there is nowhere on the ruler to type.
 * The request usually comes from a menu or a double click, whose own event
 * loop is still running; a second modal loop inside it corrupts AppKit's
 * modal session, so the panel waits for the current one to finish. */
- (void)timelineView:(id)view requestRenameMarkerWithID:(NSString *)markerID
{
  (void)view;
  if ([_document.project.timeline markerWithID: markerID] == nil)
    return;
  [self performSelector: @selector(promptForMarkerName:)
             withObject: markerID
             afterDelay: 0.0];
}

- (void)promptForMarkerName:(NSString *)markerID
{
  VETimelineMarker *marker =
    [_document.project.timeline markerWithID: markerID];
  if (marker == nil)
    return;

  NSString *label = [VETextPrompt runWithTitle: _(@"Marker")
                                         label: _(@"Name:")
                                          text: marker.label
                                       toolTip:
    _(@"The name in the timeline; markers with names become chapters of the "
      @"exported film")];
  if (label == nil)
    return;

  [self timelineView: [self timelineView]
    requestRenameMarkerWithID: markerID
                        label: label];
}

- (void)timelineView:(id)view
    requestRenameMarkerWithID:(NSString *)markerID
                        label:(NSString *)label
{
  (void)view;
  VERenameMarkerCommand *cmd =
    [[VERenameMarkerCommand alloc] initWithTimeline: _document.project.timeline
                                           markerID: markerID
                                              label: label];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

- (void)timelineView:(id)view requestRemoveMarkerWithID:(NSString *)markerID
{
  (void)view;
  VERemoveMarkerCommand *cmd =
    [[VERemoveMarkerCommand alloc] initWithTimeline: _document.project.timeline
                                           markerID: markerID];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self timelineView].selectedMarkerID = nil;
  [self refreshAfterModelChange: self];
}

- (void)timelineView:(id)view
    requestMoveMarkerWithID:(NSString *)markerID
                     toTime:(double)time
{
  (void)view;
  VEMoveMarkerCommand *cmd =
    [[VEMoveMarkerCommand alloc] initWithTimeline: _document.project.timeline
                                         markerID: markerID
                                           toTime: time];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

#pragma mark - Playhead navigation

- (void)movePlayheadTo:(double)time
{
  [self setPlayheadTime: MAX(0.0, time)];
  [[self timelineView] scrollToTime: MAX(0.0, time)];
  [_document.viewerController showTimelineAtTime: MAX(0.0, time)];
}

- (void)goToNextMarker:(id)sender
{
  (void)sender;
  VETimelineMarker *marker =
    [_document.project.timeline markerAfterTime: [self playheadTime]];
  if (marker != nil)
    [self movePlayheadTo: marker.time];
}

- (void)goToPreviousMarker:(id)sender
{
  (void)sender;
  VETimelineMarker *marker =
    [_document.project.timeline markerBeforeTime: [self playheadTime]];
  if (marker != nil)
    [self movePlayheadTo: marker.time];
}

/* The edit points are the starts and ends of the storyline clips. */
- (NSArray<NSNumber *> *)editPoints
{
  NSMutableArray<NSNumber *> *points = [NSMutableArray array];
  for (VEClip *clip in _document.project.timeline.mainTrack.clips)
    {
      [points addObject: @(clip.timelineStart)];
      [points addObject: @(clip.timelineEnd)];
    }
  [points sortUsingSelector: @selector(compare:)];
  return points;
}

- (NSNumber *)editPointAfterPlayhead
{
  for (NSNumber *point in [self editPoints])
    if ([point doubleValue] > [self playheadTime] + 1e-6)
      return point;
  return nil;
}

- (NSNumber *)editPointBeforePlayhead
{
  NSNumber *last = nil;
  for (NSNumber *point in [self editPoints])
    if ([point doubleValue] < [self playheadTime] - 1e-6)
      last = point;
  return last;
}

- (void)goToNextEdit:(id)sender
{
  (void)sender;
  NSNumber *point = [self editPointAfterPlayhead];
  if (point != nil)
    [self movePlayheadTo: [point doubleValue]];
}

- (void)goToPreviousEdit:(id)sender
{
  (void)sender;
  NSNumber *point = [self editPointBeforePlayhead];
  if (point != nil)
    [self movePlayheadTo: [point doubleValue]];
}

- (void)goToNextFrame:(id)sender
{
  (void)sender;
  [self movePlayheadTo:
    [self playheadTime] + 1.0 / _document.project.settings.fps];
}

- (void)goToPreviousFrame:(id)sender
{
  (void)sender;
  [self movePlayheadTo:
    [self playheadTime] - 1.0 / _document.project.settings.fps];
}

- (void)goToStart:(id)sender
{
  (void)sender;
  [self movePlayheadTo: 0.0];
}

- (void)goToEnd:(id)sender
{
  (void)sender;
  [self movePlayheadTo: [_document.project.timeline totalDuration]];
}

#pragma mark - TransitionPickerDelegate

/* A place for a transition is the ID of a clip and the edge of it. The cut
 * between two storyline clips is the end of the left one. */
- (NSArray *)placeAtEdge:(VETransitionEdge)edge ofClip:(VEClip *)clip
{
  VEClip *before = [_document.project.timeline clipBefore: clip];
  if (edge == VETransitionEdgeIn && before != nil)
    return @[ before.uniqueID, @(VETransitionEdgeOut) ];
  return @[ clip.uniqueID, @(edge) ];
}

- (NSArray<VEClip *> *)storylineClips
{
  return [_document.project.timeline.mainTrack.clips
    sortedArrayUsingComparator: ^NSComparisonResult(VEClip *a, VEClip *b) {
      return [@(a.timelineStart) compare: @(b.timelineStart)];
    }];
}

- (NSArray<NSArray *> *)cutsOfStoryline
{
  NSMutableArray<NSArray *> *cuts = [NSMutableArray array];
  NSArray<VEClip *> *clips = [self storylineClips];
  for (NSUInteger i = 1; i < [clips count]; i++)
    [cuts addObject: [self placeAtEdge: VETransitionEdgeIn ofClip: clips[i]]];
  return cuts;
}

/* The one nearest to the playhead. A cut is the time where the next clip
 * begins. */
- (NSArray *)nearestOfPlaces:(NSArray<NSArray *> *)places
{
  VETimeline *timeline = _document.project.timeline;
  double playhead = [self playheadTime];
  NSArray *nearest = nil;
  double smallest = DBL_MAX;
  for (NSArray *place in places)
    {
      VEClip *clip = [timeline clipWithID: place[0]];
      double time = [place[1] integerValue] == VETransitionEdgeOut
        ? clip.timelineEnd - [timeline overlapAfterClip: clip]
        : clip.timelineStart;
      if (fabs(time - playhead) < smallest)
        {
          smallest = fabs(time - playhead);
          nearest = place;
        }
    }
  return nearest;
}

/* Where a transition from the picker goes when it was not opened for one
 * edge: to every cut between selected storyline clips; with one selected
 * to the nearer of its cuts; otherwise to the cut nearest to the playhead.
 * A selected title or sound has no say in it. A film of one clip has only
 * its beginning and its end. */
- (NSArray<NSArray *> *)placesForNewTransition
{
  NSArray<VEClip *> *clips = [self storylineClips];
  NSArray<NSString *> *selected = [self timelineView].selectedClipIDs;
  NSMutableArray<NSArray *> *between = [NSMutableArray array];
  NSMutableArray<NSArray *> *beside = [NSMutableArray array];
  for (NSUInteger i = 1; i < [clips count]; i++)
    {
      BOOL left = [selected containsObject: [clips[i - 1] uniqueID]];
      BOOL right = [selected containsObject: [clips[i] uniqueID]];
      NSArray *cut = [self placeAtEdge: VETransitionEdgeIn ofClip: clips[i]];
      if (left && right)
        [between addObject: cut];
      if (left || right)
        [beside addObject: cut];
    }
  if ([between count] > 0)
    return between;

  NSArray<NSArray *> *possible = [beside count] > 0 ? beside
                                                    : [self cutsOfStoryline];
  if ([possible count] == 0 && [clips count] == 1)
    possible = @[ [self placeAtEdge: VETransitionEdgeIn ofClip: clips[0]],
                  [self placeAtEdge: VETransitionEdgeOut ofClip: clips[0]] ];
  NSArray *nearest = [self nearestOfPlaces: possible];
  return nearest != nil ? @[ nearest ] : @[];
}

- (BOOL)canAddTransition
{
  return [[self placesForNewTransition] count] > 0;
}

- (NSString *)nameOfClip:(VEClip *)clip
{
  if (clip.isTitleClip)
    return clip.titlePayload[VETitleTextKey] ?: _(@"Title");
  return [_document.project assetWithID: clip.assetID].name;
}

- (NSString *)descriptionOfPlaces:(NSArray<NSArray *> *)places
{
  if ([places count] > 1)
    return [NSString stringWithFormat:
      _(@"At the %lu cuts between the selected clips"),
      (unsigned long)[places count]];

  VEClip *clip = [_document.project.timeline clipWithID: places[0][0]];
  if ([places[0][1] integerValue] == VETransitionEdgeIn)
    return [NSString stringWithFormat: _(@"At the beginning of %@"),
                                       [self nameOfClip: clip]];
  NSArray<VEClip *> *clips = [self storylineClips];
  NSUInteger next = [clips indexOfObjectIdenticalTo: clip];
  if (next == NSNotFound || next + 1 >= [clips count])
    return [NSString stringWithFormat: _(@"At the end of %@"),
                                       [self nameOfClip: clip]];
  return [NSString stringWithFormat: _(@"Between %@ and %@"),
    [self nameOfClip: clip], [self nameOfClip: clips[next + 1]]];
}

- (void)addTransition:(VETransitionModel *)transition
             atPlaces:(NSArray<NSArray *> *)places
{
  VETimeline *timeline = _document.project.timeline;
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  double border = transition.borderWidth;
  NSString *color = transition.borderColorHex;
  for (NSArray *place in places)
    {
      /* The picker stays open while the film is being edited. */
      if ([timeline clipWithID: place[0]] == nil)
        continue;
      VETransitionEdge edge = [place[1] integerValue];
      VEAddTransitionCommand *part =
        [[VEAddTransitionCommand alloc]
            initWithTimeline: timeline
                      clipID: place[0]
                        edge: edge
              transitionType: transition.transitionID
             durationSeconds: transition.durationSeconds];
      [parts addObject: part];
      [part release];
      if (![VETransitionModel isMoveTransitionID: transition.transitionID])
        continue;
      VEClipStateCommand *look =
        [[VEClipStateCommand alloc]
            initWithTimeline: timeline
                      clipID: place[0]
                        name: _(@"Add Transition")
                    mutation: ^(VEClip *clip) {
                      VETransitionModel *added = edge == VETransitionEdgeIn
                        ? clip.transitionIn : clip.transitionOut;
                      added.borderWidth = border;
                      added.borderColorHex = color;
                    }];
      [parts addObject: look];
      [look release];
    }
  if ([parts count] == 0)
    {
      NSBeep();
      return;
    }
  VEGroupCommand *cmd =
    [[VEGroupCommand alloc] initWithName: _(@"Add Transition")
                                commands: parts];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

- (void)transitionPickerDidSelectTransition:(VETransitionModel *)transition
{
  if (transition == nil)
    return;
  NSArray<NSArray *> *places = _transitionPlaces;
  if ([TransitionPicker sharedPicker].atAllCuts)
    places = [self cutsOfStoryline];
  [self addTransition: transition atPlaces: places];
}

- (void)transitionPickerDidCancel
{
}

- (void)timelineViewDidRequestMarkIn:(id)view
{
  [self markIn: view];
}

- (void)timelineViewDidRequestMarkOut:(id)view
{
  [self markOut: view];
}

- (void)timelineViewDidRequestTrimStartToPlayhead:(id)view
{
  (void)view;
  [self trimSelectedClipEdge: VETrimEdgeLeft];
}

- (void)timelineViewDidRequestTrimEndToPlayhead:(id)view
{
  (void)view;
  [self trimSelectedClipEdge: VETrimEdgeRight];
}

- (void)timelineView:(id)view requestNudgeByFrames:(NSInteger)frames
{
  (void)view;
  [self nudgeSelectedClipsByFrames: frames];
}

/* Cuts the selected clip's start or end off where the playhead is; a
 * playhead outside the clip has nothing to cut. */
- (void)trimSelectedClipEdge:(VETrimEdge)edge
{
  NSArray<VEClip *> *selected = [[self timelineView] selectedClips];
  double playhead = [self timelineView].playheadTime;
  VEClip *clip = [selected count] == 1 ? selected.firstObject : nil;
  if (clip == nil || playhead <= clip.timelineStart
      || playhead >= clip.timelineEnd)
    {
      NSBeep();
      return;
    }
  VETrimClipCommand *cmd =
    [[VETrimClipCommand alloc] initWithTimeline: _document.project.timeline
                                         clipID: clip.uniqueID
                                           edge: edge
                                 toBoundaryTime: playhead];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

/* Clips on the storyline have no place of their own to be nudged to, so
 * only clips on the other tracks move; each nudge is one step to undo. */
- (void)nudgeSelectedClipsByFrames:(NSInteger)frames
{
  VETimeline *timeline = _document.project.timeline;
  double step = (double)frames / _document.project.settings.fps;
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  for (VEClip *clip in [[self timelineView] selectedClips])
    {
      VETrack *track = [timeline trackContainingClipID: clip.uniqueID];
      if (track == nil || track.kind == VETrackKindMain)
        continue;
      VEMoveClipCommand *part =
        [[VEMoveClipCommand alloc]
            initWithTimeline: timeline
                      clipID: clip.uniqueID
               toTrackWithID: track.uniqueID
                      atTime: MAX(0.0, clip.timelineStart + step)];
      [parts addObject: [part autorelease]];
    }
  if ([parts count] == 0)
    {
      NSBeep();
      return;
    }
  VEGroupCommand *cmd = [[VEGroupCommand alloc] initWithName: _(@"Nudge")
                                                    commands: parts];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

- (void)trimSelectedClipsBy:(double)seconds
{
  NSArray<VEClip *> *selected = [[self timelineView] selectedClips];
  if ([selected count] < 2)
    return;

  /* One step on the stack for the whole selection: the user trimmed
   * once. */
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  for (VEClip *clip in selected)
    {
      double newIn = clip.sourceIn + seconds;
      double newOut = clip.sourceOut - seconds;
      if (newIn >= newOut || newIn < 0.0)
        continue;
      VEClipStateCommand *part =
        [[VEClipStateCommand alloc]
            initWithTimeline: _document.project.timeline
                      clipID: clip.uniqueID
                        name: _(@"Trim Clips")
                    mutation: ^(VEClip *target) {
                      target.sourceIn = newIn;
                      target.sourceOut = newOut;
                    }];
      [parts addObject: [part autorelease]];
    }
  if ([parts count] == 0)
    return;

  VEGroupCommand *cmd = [[VEGroupCommand alloc] initWithName: _(@"Trim Clips")
                                                    commands: parts];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

#pragma mark - Multicam

/* How much of each clip is listened to: ten minutes cover cameras that
 * were started one after the other, and 2000 samples a second still
 * place a clip to half a millisecond. */
static const double kSyncListenSeconds = 600.0;
static const double kSyncSampleRate = 2000.0;
/* Below this the two sounds have too little in common to be trusted. */
static const double kSyncMinimumConfidence = 0.3;

- (NSError *)syncErrorWithMessage:(NSString *)message
{
  return [NSError errorWithDomain: VEAudioSyncErrorDomain
                             code: 10
                         userInfo: @{ NSLocalizedDescriptionKey: message }];
}

- (NSData *)syncSamplesOfClip:(VEClip *)clip error:(NSError **)error
{
  VEMediaAsset *asset = [_document.project assetWithID: clip.assetID];
  return [VEAudioSync monoSamplesOfFile: [asset.fileURL path]
                                   from: clip.sourceIn
                               duration: MIN(clip.sourceOut - clip.sourceIn,
                                             kSyncListenSeconds)
                             sampleRate: kSyncSampleRate
                                  error: error];
}

/* The selected clips are put in step with one of them by what they all
 * heard: the one on the storyline, or else the earliest. The others,
 * which lie on tracks of their own, move; one that would have to start
 * before the film loses its beginning instead. */
- (BOOL)synchronizeSelectedClipsByAudio:(NSError **)error
{
  VETimeline *timeline = _document.project.timeline;
  NSArray<VEClip *> *selected = [[self timelineView] selectedClips];
  if ([selected count] < 2)
    {
      if (error)
        *error = [self syncErrorWithMessage:
                   _(@"Select the clips of the cameras to synchronize.")];
      return NO;
    }

  VEClip *reference = nil;
  for (VEClip *clip in selected)
    if ([timeline trackContainingClipID: clip.uniqueID].kind
          == VETrackKindMain)
      reference = clip;
  if (reference == nil)
    for (VEClip *clip in selected)
      if (reference == nil || clip.timelineStart < reference.timelineStart)
        reference = clip;

  for (VEClip *clip in selected)
    {
      VEMediaAsset *asset = [_document.project assetWithID: clip.assetID];
      if (clip.isTitleClip || !asset.hasAudio || asset.fileURL == nil
          || fabs(clip.speed - 1.0) > 1e-9 || clip.isReversed)
        {
          if (error)
            *error = [self syncErrorWithMessage:
              _(@"Only clips with sound that play at normal speed can be "
                @"synchronized by their sound.")];
          return NO;
        }
      if (clip != reference
          && [timeline trackContainingClipID: clip.uniqueID].kind
               == VETrackKindMain)
        {
          if (error)
            *error = [self syncErrorWithMessage:
              _(@"Only one of the clips may lie on the storyline; put the "
                @"other cameras on tracks above it.")];
          return NO;
        }
    }

  NSData *heard = [self syncSamplesOfClip: reference error: error];
  if (heard == nil)
    return NO;

  NSMutableArray<VECommand *> *steps = [NSMutableArray array];
  for (VEClip *clip in selected)
    {
      if (clip == reference)
        continue;
      NSData *samples = [self syncSamplesOfClip: clip error: error];
      if (samples == nil)
        return NO;
      double offset = 0.0, confidence = 0.0;
      if (![VEAudioSync offsetOfSamples: samples
                      relativeToSamples: heard
                             sampleRate: kSyncSampleRate
                                 offset: &offset
                             confidence: &confidence]
          || confidence < kSyncMinimumConfidence)
        {
          if (error)
            *error = [self syncErrorWithMessage:
              [NSString stringWithFormat:
                _(@"%@ did not hear the same as the other clips."),
                [[_document.project assetWithID: clip.assetID] name]]];
          return NO;
        }

      /* Something the reference hears at its own time t is heard by this
       * clip at t + offset, so the clip starts offset earlier. */
      double start = reference.timelineStart - offset;
      double cut = 0.0;
      if (start < 0.0)
        {
          cut = -start;
          start = 0.0;
        }
      if (cut >= clip.sourceOut - clip.sourceIn)
        {
          if (error)
            *error = [self syncErrorWithMessage:
              [NSString stringWithFormat:
                _(@"%@ ended before the film begins."),
                [[_document.project assetWithID: clip.assetID] name]]];
          return NO;
        }
      if (cut > 0.0)
        {
          double sourceIn = clip.sourceIn + cut;
          VEClipStateCommand *trim =
            [[VEClipStateCommand alloc]
                initWithTimeline: timeline
                          clipID: clip.uniqueID
                            name: _(@"Synchronize Clips")
                        mutation: ^(VEClip *target) {
                          target.sourceIn = sourceIn;
                        }];
          [steps addObject: [trim autorelease]];
        }
      VEMoveClipCommand *move =
        [[VEMoveClipCommand alloc]
            initWithTimeline: timeline
                      clipID: clip.uniqueID
               toTrackWithID: [timeline trackContainingClipID:
                                          clip.uniqueID].uniqueID
                      atTime: start];
      [steps addObject: [move autorelease]];
    }

  VEGroupCommand *cmd =
    [[VEGroupCommand alloc] initWithName: _(@"Synchronize Clips")
                                commands: steps];
  BOOL done = [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
  return done;
}

/* nil when the cut can be made. */
- (NSString *)reasonAgainstCutToAngle:(NSInteger)angle
{
  VECutToAngleCommand *cmd =
    [[[VECutToAngleCommand alloc]
        initWithTimeline: _document.project.timeline
                   angle: angle
                  atTime: [self timelineView].playheadTime] autorelease];
  if (![cmd hasCamera])
    return _(@"There is no camera on a track of that number.");
  return [cmd isValid] ? nil : _(@"This angle is shown already.");
}

- (void)cutToAngle:(NSInteger)angle
{
  VECutToAngleCommand *cmd =
    [[VECutToAngleCommand alloc]
        initWithTimeline: _document.project.timeline
                   angle: angle
                  atTime: [self timelineView].playheadTime];
  if (![cmd isValid] || ![_document.commandStack executeCommand: cmd])
    NSBeep();
  [cmd release];
  [self refreshAfterModelChange: self];
}

- (void)timelineView:(id)view requestCutToAngle:(NSInteger)angle
{
  (void)view;
  [self cutToAngle: angle];
}

- (void)matchDurationsForSelectedClips
{
  NSArray<VEClip *> *selected = [[self timelineView] selectedClips];
  [self setDuration: [[selected firstObject] timelineDuration]
           forClips: selected
              named: _(@"Match Durations")];
}

- (NSArray<VEClip *> *)findClipWithName:(NSString *)name
{
  if (name == nil || [name length] == 0)
    return @[];

  NSString *lower = [name lowercaseString];
  NSMutableArray<VEClip *> *matches = [NSMutableArray array];
  VETimeline *timeline = _document.project.timeline;

  for (VEClip *clip in [timeline allClips])
    {
      NSString *clipName = nil;
      if (clip.isTitleClip)
        clipName = clip.titlePayload[VETitleTextKey];
      else
        {
          VEMediaAsset *asset = [_document.project assetWithID: clip.assetID];
          clipName = asset.name;
        }

      if (clipName != nil && [[clipName lowercaseString] containsString: lower])
        [matches addObject: clip];
    }
  return matches;
}

- (void)viewerDidChangePosition:(double)seconds
{
  [self setPlayheadTime: seconds];
}

@end
