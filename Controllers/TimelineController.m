/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController.h"

#import "VideoDocument.h"
#import "VETimelineView.h"
#import "VEWaveformStore.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "InspectorController.h"
#import "ViewerController.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VETimelinePasteboard.h"
#import "VEMediaEngine.h"
#import "TitlePanel.h"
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
  [super dealloc];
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
  VEMediaEngine *engine = _document.engine;
  if (engine == nil)
    return;
  NSError *error = nil;
  [engine synchronizeWithProject: _document.project error: &error];
  if (error != nil)
    NSLog(@"TimelineController: engine sync failed: %@", error.localizedDescription);
}

#pragma mark - Command helpers

- (void)handleUndo:(id)sender
{
  [_document.commandStack undo];
  [self refreshAfterUndoOrRedo: sender];
}

- (void)handleRedo:(id)sender
{
  [_document.commandStack redo];
  [self refreshAfterUndoOrRedo: sender];
}

/* An undone or redone command can change any clip or make track rows
 * appear or disappear, so the timeline view is reloaded along with the
 * engine. */
- (void)refreshAfterUndoOrRedo:(id)sender
{
  (void)sender;
  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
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
  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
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
  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
}

- (void)timelineView:(id)view requestRemoveTrackWithID:(NSString *)trackID
{
  (void)view;
  [self removeTrackWithID: trackID];
}

#pragma mark - VETimelineViewDelegate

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
  if (_document.viewerController != nil)
    {
      [self syncEngineWithTimeline];
      [_document.viewerController togglePlayPause: nil];
    }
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

- (void)timelineViewDidChangeTrackStates:(id)view
{
  (void)view;
  [self syncEngineWithTimeline];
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

- (void)timelineViewDidRequestSplitAtPlayhead:(id)view
{
  (void)view;
  NSArray<VEClip *> *selected = [[self timelineView] selectedClips];
  if ([selected count] != 1)
    return;
  VEClip *clip = selected.firstObject;
  double splitTime = [self timelineView].playheadTime;

  if (splitTime <= clip.timelineStart || splitTime >= clip.timelineEnd)
    return;

  VESplitClipCommand *cmd =
    [[VESplitClipCommand alloc] initWithTimeline: _document.project.timeline
                                         clipID: clip.uniqueID
                                         atTime: splitTime];
  [_document.commandStack executeCommand: cmd];
  [cmd release];

  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
}

- (void)timelineViewDidRequestDeleteSelected:(id)view
{
  (void)view;
  NSArray<NSString *> *selectedIDs = [self timelineView].selectedClipIDs;
  if ([selectedIDs count] == 0)
    return;

  VERemoveClipsCommand *cmd =
    [[VERemoveClipsCommand alloc] initWithTimeline: _document.project.timeline
                                           clipIDs: selectedIDs];
  [_document.commandStack executeCommand: cmd];
  [cmd release];

  [[self timelineView] deselectAll];
  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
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
  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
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

  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
}

- (void)timelineViewDidRequestCopySelected:(id)view
{
  (void)view;
  NSArray<VEClip *> *clips = [[self timelineView] selectedClips];
  if ([clips count] == 0)
    return;
  [VETimelinePasteboard copyClips: clips];
}

- (void)timelineViewDidRequestPaste:(id)view
{
  (void)view;
  NSArray<VEClip *> *clips = [VETimelinePasteboard clipsFromPasteboard];
  if ([clips count] == 0)
    return;

  VEAddClipsCommand *cmd =
    [[VEAddClipsCommand alloc] initWithTimeline: _document.project.timeline
                                         clips: clips
                                   insertAtTime: [self timelineView].playheadTime];
  [_document.commandStack executeCommand: cmd];
  [cmd release];

  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
}

- (void)timelineViewDidRequestSelectAll:(id)view
{
  (void)view;
  [[self timelineView] selectAllClips];
}

- (void)timelineView:(id)view
    requestMoveClipWithID:(NSString *)clipID
            toTrackWithID:(NSString *)trackID
                   atTime:(double)time
{
  (void)view;
  VEMoveClipCommand *cmd =
    [[VEMoveClipCommand alloc] initWithTimeline: _document.project.timeline
                                        clipID: clipID
                                 toTrackWithID: trackID
                                        atTime: time];
  [_document.commandStack executeCommand: cmd];
  [cmd release];

  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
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

  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
}

- (void)timelineView:(id)view
    requestInsertOfAssetsWithIDs:(NSArray<NSString *> *)assetIDs
                          atTime:(double)time
                   onTrackWithID:(NSString *)trackID
{
  (void)view;
  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (NSString *assetID in assetIDs)
    {
      VEMediaAsset *asset = [_document.project assetWithID: assetID];
      if (asset == nil)
        continue;
      VEClip *clip = [VEClip clipWithAssetID: assetID];
      clip.sourceIn = 0.0;
      clip.sourceOut = asset.durationSeconds > 0.0 ? asset.durationSeconds : _document.project.settings.defaultImageDuration;
      [clips addObject: clip];
    }

  if ([clips count] == 0)
    return;

  VEAddClipsCommand *cmd =
    [[VEAddClipsCommand alloc] initWithTimeline: _document.project.timeline
                                         clips: clips
                                 onTrackWithID: trackID
                                        atTime: time];
  [_document.commandStack executeCommand: cmd];
  [cmd release];

  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
}

- (void)timelineView:(id)view
    requestTransitionEditorForClipWithID:(NSString *)clipID
{
  (void)view;
  VEClip *clip = [_document.project.timeline clipWithID: clipID];
  if (clip == nil)
    return;
  [_document.inspectorController showForClip: clip];
}

#pragma mark - Title editing from timeline

- (void)timelineView:(id)view
    didDoubleClickTitleClipWithID:(NSString *)clipID
{
  (void)view;
  [self showTitleEditorForClipWithID: clipID];
}

- (void)timelineView:(id)view
    didRequestEditTitleClipWithID:(NSString *)clipID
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
  [panel showTitlePanelForClip: clip];
}

#pragma mark - TitlePanelDelegate

- (void)titlePanelDidCreateTitleClip:(VEClip *)clip
{
  if (clip == nil)
    return;

  VEAddClipsCommand *cmd =
    [[VEAddClipsCommand alloc] initWithTimeline: _document.project.timeline
                                         clips: @[clip]];
  [_document.commandStack executeCommand: cmd];
  [cmd release];

  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
}

- (void)titlePanelDidUpdateTitleClip:(VEClip *)clip
{
  (void)clip;
  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
  [_document.viewerController showTimelineAtTime: [self playheadTime]];
}

#pragma mark - TransitionPickerDelegate

- (void)transitionPickerDidSelectTransition:(VETransitionModel *)transition
{
  if (transition == nil)
    return;

  NSArray<VEClip *> *selected = [[self timelineView] selectedClips];
  if ([selected count] == 0)
    return;

  NSString *clipID = nil;
  VETransitionEdge edge = VETransitionEdgeOut;

  if ([selected count] == 1)
    {
      VEClip *clip = selected.firstObject;
      double playhead = [self timelineView].playheadTime;
      double start = clip.timelineStart;
      double end = clip.timelineEnd;
      double halfDuration = (end - start) / 2.0;

      if (fabs(playhead - start) < halfDuration)
        edge = VETransitionEdgeIn;
      else
        edge = VETransitionEdgeOut;

      clipID = clip.uniqueID;
    }
  else if ([selected count] >= 2)
    {
      VEClip *first = selected[0];
      clipID = first.uniqueID;
      edge = VETransitionEdgeOut;
    }

  if (clipID == nil)
    return;

  VEAddTransitionCommand *cmd =
    [[VEAddTransitionCommand alloc] initWithTimeline: _document.project.timeline
                                              clipID: clipID
                                                edge: edge
                                      transitionType: transition.transitionID
                                     durationSeconds: transition.durationSeconds];
  [_document.commandStack executeCommand: cmd];
  [cmd release];

  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
}

- (void)transitionPickerDidCancel
{
}

- (void)trimSelectedClipsBy:(double)seconds
{
  NSArray<VEClip *> *selected = [[self timelineView] selectedClips];
  if ([selected count] < 2)
    return;

  for (VEClip *clip in selected)
    {
      double newIn = clip.sourceIn + seconds;
      double newOut = clip.sourceOut - seconds;
      if (newIn < newOut && newIn >= 0)
        {
          clip.sourceIn = newIn;
          clip.sourceOut = newOut;
        }
    }

  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
}

- (void)matchDurationsForSelectedClips
{
  NSArray<VEClip *> *selected = [[self timelineView] selectedClips];
  if ([selected count] < 2)
    return;

  double targetDuration = [selected.firstObject timelineDuration];
  for (VEClip *clip in selected)
    {
      double currentDuration = [clip timelineDuration];
      double delta = targetDuration - currentDuration;
      double newOut = clip.sourceOut + delta;
      if (newOut > clip.sourceIn)
        clip.sourceOut = newOut;
    }

  [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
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

- (void)viewerDidRequestAddToTimeline:(id)viewer
{
  (void)viewer;
  if (_document == nil || _document.project == nil || _document.project.timeline == nil)
    return;

  VEMediaAsset *asset = [_document.viewerController currentAsset];
  if (asset == nil)
    return;

  VETimeRange *range = [_document.viewerController currentInOutRange];
  double sourceIn = range.startTime;
  double sourceOut = range.endTime;
  double dur = asset.durationSeconds;
  if (dur <= 0.0)
    dur = 5.0;
  if (sourceOut <= sourceIn)
    {
      sourceIn = 0.0;
      sourceOut = dur;
    }

  VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
  clip.sourceIn = sourceIn;
  clip.sourceOut = sourceOut;

  VEAddClipsCommand *cmd =
    [[VEAddClipsCommand alloc] initWithTimeline: _document.project.timeline
                                         clips: @[ clip ]];
  [_document.commandStack executeCommand: cmd];
  [cmd release];

  if ([self timelineView] != nil)
    [[self timelineView] reloadData];
  [self syncEngineWithTimeline];
}

@end
