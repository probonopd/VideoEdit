/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MainWindowController+Validation.h"
#import "MainWindowController+Clips.h"

#import "VideoDocument.h"
#import "TimelineController+ClipSettings.h"
#import "TimelineController+Color.h"
#import "TimelineController+Range.h"
#import "TimelineController+Recording.h"
#import "TimelineController+Suggestions.h"
#import "VECommandStack.h"
#import "VEMediaBrowserView.h"
#import "VEMulticamCommands.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETimelinePasteboard.h"
#import "VETimelineView.h"
#import "ViewerController.h"
#import "VEBuildOptions.h"
#if VE_SPEECH
#import "VETranscriptController+Edits.h"
#endif

/* A selector made from a string can be another pointer than the same one
 * written as @selector(), so none of them are compared with ==. */
static BOOL IsOneOf(SEL action, const SEL *actions, NSUInteger count)
{
  for (NSUInteger i = 0; i < count; i++)
    if (sel_isEqual(action, actions[i]))
      return YES;
  return NO;
}

#define IS_ONE_OF(action, ...) \
  IsOneOf(action, (const SEL[]){ __VA_ARGS__ }, \
          sizeof((const SEL[]){ __VA_ARGS__ }) / sizeof(SEL))

@implementation MainWindowController (Validation)

/* What the clip has to be like, for settings only some clips have. */
- (NSString *)reasonAgainstClipSetting:(SEL)action
{
  TimelineController *timeline = self.veDocument.timelineController;
  if (IS_ONE_OF(action, @selector(setClipSpeed:), @selector(showSpeedDialog:),
                @selector(showSpeedMenu:), @selector(toggleClipReversed:),
                @selector(toggleClipKeepsPitch:)))
    return [[timeline selectedClipsWithSpeed] count] > 0 ? nil
      : _(@"Select a video or sound clip; titles, photos and freeze frames "
          @"have no speed.");

  NSArray<VEClip *> *withSound = [timeline selectedClipsWithSound];
  if (IS_ONE_OF(action, @selector(toggleClipMuted:), @selector(setClipVolume:),
                @selector(toggleClipFadeIn:), @selector(toggleClipFadeOut:),
                @selector(toggleClipNormalized:), @selector(resetClipVolume:),
                @selector(toggleClipVoiceEnhanced:))
      && [withSound count] == 0)
    return _(@"Select a clip that has sound.");
  if (sel_isEqual(action, @selector(resetClipVolume:)))
    {
      for (VEClip *clip in withSound)
        if ([timeline hasChangedVolume: clip])
          return nil;
      return _(@"The volume is not changed.");
    }

  NSArray<VEClip *> *withPicture = [timeline selectedClipsWithPicture];
  if (IS_ONE_OF(action, @selector(rotateClip:), @selector(flipClip:),
                @selector(setClipFillsFrame:),
                @selector(resetClipRotation:), @selector(toggleClipEffect:),
                @selector(applyClipLook:), @selector(removeClipEffects:),
                @selector(toggleClipPictureFadeIn:),
                @selector(toggleClipPictureFadeOut:),
                @selector(chooseClipTransition:))
      && [withPicture count] == 0)
    return _(@"Select a clip that has a picture.");
  if (sel_isEqual(action, @selector(resetClipRotation:)))
    {
      for (VEClip *clip in withPicture)
        if (clip.rotationDegrees != 0.0 || clip.flipHorizontal
            || clip.flipVertical)
          return nil;
      return _(@"The picture is neither rotated nor flipped.");
    }
  if (sel_isEqual(action, @selector(setClipFillsFrame:)))
    {
      NSArray<VEClip *> *clips = [timeline selectedClipsOfOtherShape];
      for (VEClip *clip in clips)
        if (clip.autoMotionPreset == VEAutoMotionPresetNone)
          return nil;
      return [clips count] > 0
        ? _(@"A picture with a Motion always fills the frame.")
        : _(@"The picture has the same proportions as the film.");
    }
  if (sel_isEqual(action, @selector(removeClipEffects:)))
    {
      for (VEClip *clip in withPicture)
        if ([clip.effects count] > 0)
          return nil;
      return _(@"There are no effects on this clip.");
    }
  if (sel_isEqual(action, @selector(removeClipTransitions:)))
    return [timeline selectedClipsHaveTransitions] ? nil
      : _(@"There is no transition at this clip.");
  return nil;
}

- (NSString *)reasonAgainstPlayheadMove:(SEL)action
{
  VETimeline *timeline = self.veDocument.project.timeline;
  TimelineController *controller = self.veDocument.timelineController;
  double now = [controller playheadTime];
  if (IS_ONE_OF(action, @selector(goToStart:), @selector(goToPreviousFrame:)))
    return now > 0.0 ? nil : _(@"The playhead is at the start.");
  if (sel_isEqual(action, @selector(goToNextMarker:)))
    return [timeline markerAfterTime: now] != nil ? nil
      : _(@"There is no marker after the playhead.");
  if (sel_isEqual(action, @selector(goToPreviousMarker:)))
    return [timeline markerBeforeTime: now] != nil ? nil
      : _(@"There is no marker before the playhead.");
  if (sel_isEqual(action, @selector(goToNextEdit:)))
    return [controller editPointAfterPlayhead] != nil ? nil
      : _(@"There is no cut after the playhead.");
  if (sel_isEqual(action, @selector(goToPreviousEdit:)))
    return [controller editPointBeforePlayhead] != nil ? nil
      : _(@"There is no cut before the playhead.");
  return nil;
}

- (NSString *)reasonAgainstAction:(SEL)action tag:(NSInteger)tag
{
#if VE_SPEECH
  if ([VETranscriptController handlesAction: action])
    return [self.transcriptController reasonAgainstAction: action];
#endif
  VideoDocument *document = self.veDocument;
  TimelineController *controller = document.timelineController;
  VETimeline *timeline = document.project.timeline;
  VETimelineView *view = self.timelineView;
  NSArray<VEClip *> *selected = [view selectedClips];
  VEClip *first = [selected firstObject];
  VETrack *firstTrack = first == nil ? nil
    : [timeline trackContainingClipID: first.uniqueID];

  if (sel_isEqual(action, @selector(undo:)))
    return [document.commandStack canUndo] ? nil
      : _(@"There is nothing to undo.");
  if (sel_isEqual(action, @selector(redo:)))
    return [document.commandStack canRedo] ? nil
      : _(@"There is nothing to redo.");

  if (IS_ONE_OF(action, @selector(selectAll:), @selector(findClip:),
                @selector(showExportPanel:), @selector(zoomToFitAll:),
                @selector(goToEnd:), @selector(goToNextFrame:))
      && [[timeline allClips] count] == 0)
    return _(@"There are no clips in the timeline yet.");
  if (sel_isEqual(action, @selector(toggleTimelinePlayback:))
      && [[timeline allClips] count] == 0
      && [[self.mediaBrowser selectedAssets] count] == 0)
    return _(@"There is nothing to play yet.");
  if (view.selectedSubtitleID != nil
      && IS_ONE_OF(action, @selector(delete:), @selector(deleteSelected:)))
    return nil;
  if (IS_ONE_OF(action, @selector(cut:), @selector(copy:), @selector(delete:),
                @selector(deleteSelected:), @selector(duplicateSelected:),
                @selector(deselectAll:), @selector(zoomToSelection:),
                @selector(setClipColorLabel:), @selector(showClipInInspector:))
      && first == nil)
    return _(@"Select a clip in the timeline first.");
  if (sel_isEqual(action, @selector(paste:)))
    return [[VETimelinePasteboard clipsFromPasteboard] count] > 0 ? nil
      : _(@"Copy a clip first.");

  if (sel_isEqual(action, @selector(splitAtPlayhead:)))
    return [[controller clipsToSplit] count] > 0 ? nil
      : _(@"Put the playhead inside a clip.");
  if (IS_ONE_OF(action, @selector(trimStartToPlayhead:),
                @selector(trimEndToPlayhead:)))
    {
      double now = [controller playheadTime];
      return [selected count] == 1 && now > first.timelineStart
             && now < first.timelineEnd ? nil
        : _(@"Select one clip and put the playhead inside it.");
    }
  if (IS_ONE_OF(action, @selector(nudgeLeft:), @selector(nudgeRight:)))
    {
      BOOL beside = NO;
      for (VEClip *clip in selected)
        if ([timeline trackContainingClipID: clip.uniqueID].kind
              != VETrackKindMain)
          {
            if (sel_isEqual(action, @selector(nudgeRight:))
                || clip.timelineStart > 0.0)
              return nil;
            beside = YES;
          }
      if (beside)
        return _(@"The clip is at the start of the film.");
      return _(@"Select a clip above or below the storyline; clips on the "
               @"storyline follow each other.");
    }
  if (sel_isEqual(action, @selector(addFreezeFrame:)))
    return [controller canAddFreezeFrameAtPlayhead] ? nil
      : _(@"Put the playhead over a clip on the storyline.");
  if (sel_isEqual(action, @selector(zoomToArea:)))
    return [controller clipToZoom] != nil ? nil
      : _(@"Select a clip, or put the playhead over one, at least a second "
          @"before its end.");
  if (IS_ONE_OF(action, @selector(zoomToClicks:), @selector(shortenWaiting:)))
    return [[controller recordingsMeant] count] > 0 ? nil
      : _(@"Select a screen recording that was made with VideoEdit.");
  if (sel_isEqual(action, @selector(removeZoom:)))
    return [controller canRemoveZoom] ? nil
      : _(@"Put the playhead where the picture is enlarged.");
  if (sel_isEqual(action, @selector(goToPreviousKeyframe:)))
    return [controller keyframeInDirection: -1] != nil ? nil
      : _(@"There is no keyframe before the playhead in the selected clip.");
  if (sel_isEqual(action, @selector(goToNextKeyframe:)))
    return [controller keyframeInDirection: 1] != nil ? nil
      : _(@"There is no keyframe after the playhead in the selected clip.");
  if (sel_isEqual(action, @selector(removeKeyframe:)))
    return [controller keyframeInDirection: 0] != nil ? nil
      : _(@"Select a clip and put the playhead on one of its keyframes.");
  if (sel_isEqual(action, @selector(matchColor:)))
    return [controller reasonAgainstMatchingColor];
  if (IS_ONE_OF(action, @selector(hideArea:),
                @selector(hideAreaFromPlayhead:), @selector(setWhiteBalance:)))
    return [controller clipToHideIn] != nil ? nil
      : _(@"Select a clip with a picture, or put the playhead over one.");
  if (sel_isEqual(action, @selector(addKeystrokeCaptions:)))
    return [controller reasonAgainstKeystrokeCaptions];
  if (sel_isEqual(action, @selector(editClipTitle:)))
    return [selected count] == 1 && first.isTitleClip ? nil
      : _(@"Select one title.");
  if (sel_isEqual(action, @selector(locateMissingMedia:)))
    return [[self.veDocument missingFiles] count] > 0 ? nil
      : _(@"No media is missing.");
  if (sel_isEqual(action, @selector(replaceMedia:)))
    return [selected count] == 1 && !first.isTitleClip ? nil
      : _(@"Select one clip that is not a title.");
  if (sel_isEqual(action, @selector(rippleDeleteSelected:)))
    return [selected count] == 1 && firstTrack.kind == VETrackKindMain ? nil
      : _(@"Select one clip on the storyline.");
  if (sel_isEqual(action, @selector(matchDurations:)))
    {
      if ([selected count] < 2)
        return _(@"Select two or more clips.");
      return [[controller clips: selected
                withoutDuration: [first timelineDuration]] count] > 0 ? nil
        : _(@"These clips are as long as they can be made to match.");
    }
  if (sel_isEqual(action, @selector(showDurationDialog:)))
    return [[controller selectedClipsWithoutSpeed] count] > 0 ? nil
      : _(@"Select photos, titles or freeze frames; for a video choose "
          @"Speed.");
  if (sel_isEqual(action, @selector(endClipsWithFilm:)))
    return [[controller selectedClipsOutlastingFilm] count] > 0 ? nil
      : _(@"Select music that goes on after the last picture.");
  if (IS_ONE_OF(action, @selector(insertMediaAtPlayhead:),
                @selector(appendMediaToFilm:)))
    return [[self.mediaBrowser selectedAssets] count] > 0 ? nil
      : _(@"Select something in the library first.");
  if (sel_isEqual(action, @selector(addTransition:)))
    return [controller canAddTransition] ? nil
      : _(@"Put a clip on the storyline first.");

  if (IS_ONE_OF(action, @selector(markIn:), @selector(markOut:),
                @selector(clearInAndOut:), @selector(rippleDeleteRange:),
                @selector(liftRange:)))
    return [controller reasonAgainstRangeAction: action];
  if (sel_isEqual(action, @selector(removeCurrentTrack:)))
    return view.currentTrack != nil
           && [controller canRemoveTrackWithID: view.currentTrack.uniqueID]
      ? nil : _(@"Click the name of an added track first.");
  if (IS_ONE_OF(action, @selector(toggleTrackMuted:),
                @selector(toggleTrackSoloed:)))
    return view.currentTrack != nil
           && view.currentTrack.kind != VETrackKindTitles
      ? nil : _(@"Click the name of a track with sound first.");
  if (sel_isEqual(action, @selector(toggleTrackHidden:)))
    return view.currentTrack != nil
           && view.currentTrack.mediaType == VETrackMediaTypeVideo
      ? nil : _(@"Click the name of a track with pictures first.");
  if (sel_isEqual(action, @selector(synchronizeClipsByAudio:)))
    return [selected count] > 1 ? nil
      : _(@"Select the clips of the cameras to synchronize.");
  if (sel_isEqual(action, @selector(cutToAngle:)))
    return [controller reasonAgainstCutToAngle: tag];
  if (sel_isEqual(action, @selector(renameMedia:)))
    return [[self.mediaBrowser selectedAssets] count] == 1 ? nil
      : _(@"Select one item in the library first.");
  if (sel_isEqual(action, @selector(exportSubtitles:)))
    return [document.project.subtitles count] > 0 ? nil
      : _(@"This project has no subtitles.");

  NSString *reason = [self reasonAgainstClipSetting: action];
  return reason != nil ? reason : [self reasonAgainstPlayheadMove: action];
}

/* What the terms mean that the title alone does not explain, or nil. */
- (NSString *)explanationOfAction:(SEL)action
{
#if VE_SPEECH
  if ([VETranscriptController handlesAction: action])
    return [VETranscriptController explanationOfAction: action];
#endif
  if (sel_isEqual(action, @selector(toggleTrackMuted:)))
    return _(@"Mute: silences this track, in the exported film too");
  if (sel_isEqual(action, @selector(toggleTrackSoloed:)))
    return _(@"Solo: only this track and others set to solo are heard");
  if (sel_isEqual(action, @selector(toggleTrackHidden:)))
    return _(@"Hide: leaves the pictures and titles of this track out, in "
             @"the exported film too");
  if (sel_isEqual(action, @selector(markIn:)))
    return _(@"In point: the range begins at the playhead (I). Again at the "
             @"same place takes it away.");
  if (sel_isEqual(action, @selector(markOut:)))
    return _(@"Out point: the range ends at the playhead (O). Again at the "
             @"same place takes it away.");
  if (sel_isEqual(action, @selector(clearInAndOut:)))
    return _(@"Takes both points away. The film stays as it is.");
  if (sel_isEqual(action, @selector(rippleDeleteRange:)))
    return _(@"Takes everything between the In point and the Out point out of "
             @"all tracks. What comes after it moves up.");
  if (sel_isEqual(action, @selector(liftRange:)))
    return _(@"Takes everything between the In point and the Out point out of "
             @"all tracks and leaves the gap. Nothing else moves.");
  return nil;
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  NSString *reason = [self reasonAgainstAction: [item action]
                                           tag: [item tag]];
  [item setState: [self stateOfItem: item]];
  [item setToolTip: reason ?: [self explanationOfAction: [item action]]];
  return reason == nil;
}

@end
