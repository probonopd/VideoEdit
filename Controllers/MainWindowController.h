/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "VEBuildOptions.h"

@class VEMediaBrowserView;
@class ViewerController;
@class VETimelineView;
@class VETimelineLayout;
@class VEProject;
@class VideoDocument;
@class InspectorController;
@class MediaLibraryController;
@class TimelineController;
#if VE_SPEECH
@class VETranscriptController;
#endif

@interface MainWindowController : NSWindowController

@property (nonatomic, readonly) VEMediaBrowserView *mediaBrowser;
@property (nonatomic, readonly) ViewerController *viewerController;
@property (nonatomic, readonly) VETimelineView *timelineView;
@property (nonatomic, readonly) VETimelineLayout *timelineLayout;
@property (nonatomic, assign) VideoDocument *veDocument;
#if VE_SPEECH
@property (nonatomic, readonly) VETranscriptController *transcriptController;
#endif
@property (nonatomic, readonly, getter=isInspectorVisible) BOOL inspectorVisible;

- (void)setInspectorController:(InspectorController *)controller;
- (void)setMediaLibraryController:(MediaLibraryController *)controller;
- (void)setTimelineController:(TimelineController *)controller;

- (void)showExportPanel:(id)sender;
- (void)importMedia:(id)sender;
/* Put what is selected in the library into the film. */
- (void)insertMediaAtPlayhead:(id)sender;
- (void)appendMediaToFilm:(id)sender;
- (void)showTitlePanel:(id)sender;
- (void)showTransitionPicker:(id)sender;
- (void)addTitle:(id)sender;
- (void)addTransition:(id)sender;
- (void)toggleTimelinePlayback:(id)sender;
- (void)toggleInspector:(id)sender;
- (void)trimStartToPlayhead:(id)sender;
- (void)trimEndToPlayhead:(id)sender;
- (void)nudgeLeft:(id)sender;
- (void)nudgeRight:(id)sender;
- (void)renameMedia:(id)sender;
- (void)synchronizeClipsByAudio:(id)sender;
/* The angle is the sender's tag. */
- (void)cutToAngle:(id)sender;
- (void)splitAtPlayhead:(id)sender;
- (void)addFreezeFrame:(id)sender;
- (void)deleteSelected:(id)sender;
- (void)rippleDeleteSelected:(id)sender;
- (void)toggleSnapping:(id)sender;
- (void)zoomIn:(id)sender;
- (void)zoomOut:(id)sender;
- (void)zoomToFitAll:(id)sender;
- (void)zoomToSelection:(id)sender;
/* Pops up the speed choices of Clip > Speed, for the toolbar. */
- (void)showSpeedMenu:(id)sender;
- (void)handleUndo:(id)sender;
- (void)handleRedo:(id)sender;
- (void)cut:(id)sender;
- (void)copy:(id)sender;
- (void)paste:(id)sender;
- (void)selectAll:(id)sender;
- (void)deselectAll:(id)sender;
- (void)duplicateSelected:(id)sender;
- (void)sortByTag:(id)sender;
- (void)replaceMedia:(id)sender;
- (void)matchDurations:(id)sender;
- (void)findClip:(id)sender;
- (void)setGridInterval:(id)sender;
- (void)muteAllTracks:(id)sender;
- (void)soloAllTracks:(id)sender;
/* The sender's tag is the VETrackKind to add. */
- (void)addTrack:(id)sender;
/* Removes the timeline's current track (the row last clicked or added). */
- (void)removeCurrentTrack:(id)sender;
- (void)setSafeAreaMode:(id)sender;

@end
