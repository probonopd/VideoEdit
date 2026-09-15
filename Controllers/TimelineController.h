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

@interface TimelineController : NSObject <TitlePanelDelegate, TransitionPickerDelegate, ViewerControllerDelegate>
{
  VideoDocument *_document;
  VEWaveformStore *_waveformStore;
}

@property (nonatomic, assign) VideoDocument *document;

- (void)setTimelineView:(VETimelineView *)view;
- (VETimelineView *)timelineView;
- (void)setPlayheadTime:(double)seconds;
- (double)playheadTime;
- (void)syncEngineWithTimeline;
- (void)toggleTimelinePlayback:(id)sender;
- (void)handleUndo:(id)sender;
- (void)handleRedo:(id)sender;
/* Brings views and engine up to date after the command stack moved. */
- (void)refreshAfterUndoOrRedo:(id)sender;

/* Track management shared by the Timeline menu and the timeline's context
 * menu; both go through the command stack so they can be undone. */
- (void)addTrackOfKind:(VETrackKind)kind;
- (BOOL)canRemoveTrackWithID:(NSString *)trackID;
- (void)removeTrackWithID:(NSString *)trackID;
- (void)timelineViewDidRequestCopySelected:(id)view;
- (void)timelineViewDidRequestPaste:(id)view;
- (void)timelineViewDidRequestSelectAll:(id)view;
- (void)timelineViewDidRequestDeleteSelected:(id)view;
- (void)timelineViewDidRequestRippleDeleteSelected:(id)view;
- (void)timelineViewDidRequestSplitAtPlayhead:(id)view;
- (void)trimSelectedClipsBy:(double)seconds;
- (void)matchDurationsForSelectedClips;
- (NSArray<VEClip *> *)findClipWithName:(NSString *)name;

@end
