/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VideoDocument;
@class VETimelineView;
@class VEWaveformStore;
@protocol TitlePanelDelegate;
@protocol TransitionPickerDelegate;

#import "TitlePanel.h"
#import "TransitionPicker.h"
#import "ViewerController.h"
#import "VETrack.h"
#import "VEEditingCommands.h"

@interface TimelineController : NSObject <TitlePanelDelegate, TransitionPickerDelegate, ViewerControllerDelegate>
{
  VideoDocument *_document;
  VEWaveformStore *_waveformStore;
  /* What the transition picker was opened for, see -placeAtEdge:ofClip:. */
  NSArray<NSArray *> *_transitionPlaces;
  /* The clip whose edge is being dragged, see the category Trimming. */
  NSString *_trimClipID;
  VEProject *_trimProject;
  double _trimBegins;
}

@property (nonatomic, assign) VideoDocument *document;

- (void)setTimelineView:(VETimelineView *)view;
- (VETimelineView *)timelineView;

/* Moves the playhead, and shows the film there. */
- (void)movePlayheadTo:(double)time;
- (void)setPlayheadTime:(double)seconds;
- (double)playheadTime;
- (void)syncEngineWithTimeline;
- (void)toggleTimelinePlayback:(id)sender;
- (void)handleUndo:(id)sender;
- (void)handleRedo:(id)sender;
/* Brings the timeline view and the engine up to date after a command, an
 * undo or a redo changed the project. */
- (void)refreshAfterModelChange:(id)sender;

/* Track management shared by the Timeline menu and the timeline's context
 * menu; both go through the command stack so they can be undone. */
- (void)addTrackOfKind:(VETrackKind)kind;
- (BOOL)canRemoveTrackWithID:(NSString *)trackID;
- (void)removeTrackWithID:(NSString *)trackID;
- (void)timelineViewDidChangeSelection:(id)view;
- (void)timelineViewDidRequestDuplicateSelected:(id)view;
- (void)timelineViewDidRequestCopySelected:(id)view;
- (void)timelineViewDidRequestPaste:(id)view;
- (void)timelineViewDidRequestSelectAll:(id)view;
- (void)timelineViewDidRequestDeleteSelected:(id)view;
- (void)timelineViewDidRequestRippleDeleteSelected:(id)view;
- (void)timelineViewDidRequestSplitAtPlayhead:(id)view;

- (NSArray<VEClip *> *)clipsToSplit;
- (void)cutSelectedClips;
- (void)toggleMuteOfAllTracks;
- (void)toggleSoloOfAllTracks;
- (void)showTitleEditorForClipWithID:(NSString *)clipID;
/* Opens the transition picker for the selected clips or the cut nearest to
 * the playhead, or for one end of a clip. */
- (void)chooseTransition;
- (void)chooseTransitionForClipWithID:(NSString *)clipID
                                 edge:(VETransitionEdge)edge;
/* Whether there is a place for a transition to go to. */
- (BOOL)canAddTransition;

/* Holds the picture at the playhead of the main storyline for a while,
 * moving what follows later. */
- (BOOL)canAddFreezeFrameAtPlayhead;
- (void)addFreezeFrameAtPlayhead;
/* Markers and playhead navigation (SPEC 9, SPEC 42). */
- (void)addMarkerAtPlayhead:(id)sender;
- (void)goToNextMarker:(id)sender;
- (void)goToPreviousMarker:(id)sender;
- (void)setLabelColorHex:(NSString *)hex onSelectedClips:(BOOL)selectedOnly;
- (void)goToNextEdit:(id)sender;
- (void)goToPreviousEdit:(id)sender;
/* The cuts of the storyline around the playhead, or nil. */
- (NSNumber *)editPointAfterPlayhead;
- (NSNumber *)editPointBeforePlayhead;
- (void)goToNextFrame:(id)sender;
- (void)goToPreviousFrame:(id)sender;
- (void)goToStart:(id)sender;
- (void)goToEnd:(id)sender;
- (void)timelineView:(id)view
    requestRenameMarkerWithID:(NSString *)markerID
                        label:(NSString *)label;

- (void)trimSelectedClipsBy:(double)seconds;
- (void)trimSelectedClipEdge:(VETrimEdge)edge;
- (void)nudgeSelectedClipsByFrames:(NSInteger)frames;

/* Multicam: puts the selected cameras' clips in step by their sound, and
 * cuts to the camera on track V<angle> at the playhead. */
- (BOOL)synchronizeSelectedClipsByAudio:(NSError **)error;
- (NSString *)reasonAgainstCutToAngle:(NSInteger)angle;
- (void)cutToAngle:(NSInteger)angle;
/* Makes the selected clips as long as the first of them, or as long as
 * their media lasts. */
- (void)matchDurationsForSelectedClips;
- (NSArray<VEClip *> *)findClipWithName:(NSString *)name;

@end
