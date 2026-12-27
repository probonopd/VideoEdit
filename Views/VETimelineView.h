/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "VEBuildOptions.h"

#import "VETimelineLayout.h"
#import "VETimeRange.h"
#import "VETransitionModel.h"

@class VEProject;
@class VEClip;
@class VETimeline;
@class VESubtitle;
@class VEWaveformStore;

/* Whoever moved the playhead, the film that plays included. The object is the
 * timeline view. */
extern NSString * const VETimelinePlayheadDidMoveNotification;

/* The timeline asks its delegate to perform every model change so all
 * edits flow through the command stack (SPEC 14) and the view itself
 * stays stateless about the edit. Drag previews are drawn locally but
 * never mutate the model; final values are handed over on mouse-up. */
@protocol VETimelineViewDelegate <NSObject>
@optional
- (void)timelineViewDidChangeSelection:(id)view;
- (void)timelineViewDidChangePlayhead:(id)view;
- (void)timelineViewDidRequestTogglePlayback:(id)view;
- (void)timelineViewDidZoom:(id)view;
- (void)timelineViewDidChangeSnapping:(id)view;
- (void)timelineViewDidRequestSplitAtPlayhead:(id)view;
- (void)timelineViewDidRequestDeleteSelected:(id)view;
- (void)timelineViewDidRequestRippleDeleteSelected:(id)view;
- (void)timelineViewDidRequestDuplicateSelected:(id)view;
- (void)timelineViewDidRequestCutSelected:(id)view;
- (void)timelineViewDidRequestCopySelected:(id)view;
- (void)timelineViewDidRequestPaste:(id)view;
- (void)timelineViewDidRequestSelectAll:(id)view;
- (void)timelineViewDidRequestUndo:(id)view;
- (void)timelineViewDidRequestRedo:(id)view;
- (void)timelineViewDidRequestZoomToFit:(id)view;
- (void)timelineViewDidRequestNextEdit:(id)view;
- (void)timelineViewDidRequestPreviousEdit:(id)view;
- (void)timelineViewDidRequestTrimStartToPlayhead:(id)view;
- (void)timelineViewDidRequestTrimEndToPlayhead:(id)view;
- (void)timelineViewDidRequestMarkIn:(id)view;
- (void)timelineViewDidRequestMarkOut:(id)view;
/* Moves the selected clips on their tracks by whole frames. */
- (void)timelineView:(id)view requestNudgeByFrames:(NSInteger)frames;
/* Multicam: the number keys cut to the camera on V1, V2, ... */
- (void)timelineView:(id)view requestCutToAngle:(NSInteger)angle;
/* Tracks are named by their uniqueID: several tracks can share a kind. */
- (void)timelineView:(id)view
    requestMoveClipWithID:(NSString *)clipID
          andClipsWithIDs:(NSArray<NSString *> *)companionIDs
            toTrackWithID:(NSString *)trackID
                   atTime:(double)time;
- (void)timelineView:(id)view
       requestTrimClipWithID:(NSString *)clipID
                        edge:(VETrimEdge)edge
                       toTime:(double)time;
/* Sent while the edge is dragged, and when it is over whether it was let go
 * or given up. */
- (void)timelineView:(id)view
     isTrimmingClipWithID:(NSString *)clipID
                     edge:(VETrimEdge)edge
                   toTime:(double)time;
- (void)timelineViewDidEndTrimming:(id)view;
- (void)timelineView:(id)view
    requestInsertOfAssetsWithIDs:(NSArray<NSString *> *)assetIDs
                          atTime:(double)time
                   onTrackWithID:(NSString *)trackID;
/* Files from another application, or from the library of another project. */
- (void)timelineView:(id)view
    requestInsertOfFiles:(NSArray<NSURL *> *)files
                  atTime:(double)time
           onTrackWithID:(NSString *)trackID;
/* The menu for the selected clips, and the choices for their speed. */
- (NSMenu *)menuForClipsInTimelineView:(id)view;
- (NSMenu *)speedMenuForTimelineView:(id)view;
- (void)timelineView:(id)view
         requestMute:(BOOL)mute
       ofTrackWithID:(NSString *)trackID;
- (void)timelineView:(id)view
         requestSolo:(BOOL)solo
       ofTrackWithID:(NSString *)trackID;
- (void)timelineView:(id)view
       requestHidden:(BOOL)hidden
       ofTrackWithID:(NSString *)trackID;
/* J, K and L: -1 plays backward, 0 stops, 1 plays. */
- (void)timelineView:(id)view requestShuttle:(NSInteger)direction;
/* The menu of a track's header and of the empty places of its row, for the
 * current track; without it there is none. */
- (NSMenu *)menuForTrackInTimelineView:(id)view;
- (void)timelineView:(id)view
    requestResizeTrackWithID:(NSString *)trackID
                    toHeight:(CGFloat)height;
- (void)timelineView:(id)view
    didDoubleClickTitleClipWithID:(NSString *)clipID;
/* A subtitle was clicked; opens is set for a double click. */
- (void)timelineView:(id)view
    didSelectSubtitleWithID:(NSString *)subtitleID
                      opens:(BOOL)opens;
- (void)timelineView:(id)view requestAddMarkerAtTime:(double)time;
- (void)timelineView:(id)view requestRenameMarkerWithID:(NSString *)markerID;
- (void)timelineView:(id)view requestRemoveMarkerWithID:(NSString *)markerID;
- (void)timelineView:(id)view
    requestMoveMarkerWithID:(NSString *)markerID
                     toTime:(double)time;
@end

#if VE_SPEECH
@class VEFilmSpeech;
#endif

/* Single custom timeline surface (PLAN decision 9): one view draws one
 * row per track and their clips straight from layout queries over the
 * model - no per-clip GUI objects (SPEC 33). Handles selection, trim,
 * move, rubber band, playhead scrubbing, keyboard editing and drag &
 * drop from the media browser. */
@interface VETimelineView : NSView

@property (nonatomic, assign) id <VETimelineViewDelegate> delegate;

/* Retained: the timeline view may outlive a project replacement. */
@property (nonatomic, retain) VEProject *project;

@property (nonatomic, retain) VETimelineLayout *layout;

#if VE_SPEECH
/* The words that are written on the clips when there is room. */
@property (nonatomic, retain) VEFilmSpeech *speech;
#endif

/* What is written on a clip: the name of its media or the first line of
 * its title. */
- (NSString *)labelOfClip:(VEClip *)clip;
/* The ruler stays at the upper edge of what is visible. */
- (NSRect)rulerRect;
/* Where the rows begin to be seen, below the ruler and the subtitles. */
- (CGFloat)rowsTop;

/* The text on clips, in the size the preferences ask for. */
- (NSFont *)clipLabelFont;

/* The clips, by their unique IDs, whose file is gone, and its path. They
 * are drawn in stripes and have a tooltip that names the file. */
@property (nonatomic, copy)
  NSDictionary<NSString *, NSString *> *missingFiles;

- (NSString *)view:(NSView *)view
  stringForToolTip:(NSToolTipTag)tag
             point:(NSPoint)point
          userData:(void *)data;

/* The subtitles have a slim row below the ruler, always in sight like it,
 * while the film has any. One of them can be selected, which deselects the
 * clips. */
@property (nonatomic, copy) NSString *selectedSubtitleID;
- (NSRect)subtitleRow;
- (NSRect)rectForSubtitle:(VESubtitle *)subtitle;
/* The one drawn under this point, or nil. */
- (VESubtitle *)subtitleAtPoint:(NSPoint)point;
/* What is shown when the subtitles of the film have changed. */
- (void)reloadSubtitles;

/* The marker the user clicked on the ruler, or nil. */
@property (nonatomic, copy) NSString *selectedMarkerID;

/* The marker drawn under this point on the ruler, or nil. */
- (NSString *)markerIDAtPoint:(NSPoint)point;

/* Scrolls so that this time is visible. */
- (void)scrollToTime:(double)time;

/* Not retained; owned by the timeline controller. */
@property (nonatomic, assign) VEWaveformStore *waveformStore;

/* The closed peak envelope drawn inside a clip, or nil when the sound of
 * the clip has not been read yet. */
- (NSBezierPath *)waveformPathForClip:(VEClip *)clip
                               inRect:(NSRect)inner
                                  atX:(CGFloat)startX;

@property (nonatomic, assign) double playheadTime;

/* Where the range that is worked on begins and ends; NAN when not set. Like
 * the playhead and the selection they are no part of the film. */
@property (nonatomic, assign) double inPoint;
@property (nonatomic, assign) double outPoint;
/* From one to the other; a missing one is the beginning or the end of the
 * film. nil when none is set or nothing of the film is between them. */
- (VETimeRange *)markedRange;
@property (nonatomic, copy) NSArray<NSString *> *selectedClipIDs;
@property (nonatomic, assign, getter=isSnappingEnabled) BOOL snappingEnabled;
@property (nonatomic, assign) double gridInterval;

/* The row the user last clicked, or the one just added: what Timeline >
 * Remove Track acts on. Cleared when the track leaves the timeline. */
@property (nonatomic, retain) VETrack *currentTrack;

/* The nearest thing an edge or the playhead snaps to (clip edges, the
 * playhead, markers, the start of the film), or the time itself when
 * nothing is near enough or snapping is off. */
- (double)snappedTime:(double)time excluding:(NSArray<NSString *> *)excluded;

/* Track headers: the column at the left edge that carries each track's
 * name and its mute, solo and hide buttons. Laid out against the visible area,
 * so they stay put while the film scrolls. */
@property (nonatomic, readonly) CGFloat headerWidth;
- (NSRect)headerRectForTrack:(VETrack *)track;
- (NSRect)muteButtonRectForTrack:(VETrack *)track;
- (NSRect)soloButtonRectForTrack:(VETrack *)track;
- (NSRect)hideButtonRectForTrack:(VETrack *)track;
- (void)toggleMuteForTrack:(VETrack *)track;
- (void)toggleSoloForTrack:(VETrack *)track;
- (void)toggleHiddenForTrack:(VETrack *)track;
- (BOOL)isMuteButtonAtPoint:(NSPoint)p outTrack:(VETrack **)outTrack;
- (BOOL)isSoloButtonAtPoint:(NSPoint)p outTrack:(VETrack **)outTrack;
- (BOOL)isHideButtonAtPoint:(NSPoint)p outTrack:(VETrack **)outTrack;

/* Total duration currently displayed (drives content sizing). */
@property (nonatomic, readonly) double displayedDuration;

@property (nonatomic, copy) NSArray<NSString *> *foundClipIDs;
@property (nonatomic, assign) NSInteger currentFoundClipIndex;

/* Whether the mouse is moving or trimming something or drawing a selection
 * right now, which a change of the film from outside would disturb. */
@property (nonatomic, readonly, getter=isDragging) BOOL dragging;

- (void)reloadData;
- (void)navigateToNextMatch;
- (void)navigateToPreviousMatch;
- (void)selectCurrentFoundClip;
- (void)clearSearchResults;
- (void)zoomIn;
- (void)zoomOut;
- (void)zoomToFit;
- (void)zoomToFitAll;
- (void)zoomToSelection;

- (void)selectAllClips;
- (void)deselectAll;
- (VEClip *)firstSelectedClip;
- (NSArray<VEClip *> *)selectedClips;

/* The badge that shows a clip's speed and opens the choices when clicked;
 * empty when the clip plays as filmed or is too short for it. */
- (NSRect)speedBadgeRectForClip:(VEClip *)clip inTrack:(VETrack *)track;
/* The microphone on a clip with Enhance Voice, empty on others. */
- (NSRect)voiceBadgeRectForClip:(VEClip *)clip inTrack:(VETrack *)track;

/* Asks the enclosing scroll view to bring the playhead into view. */
- (void)revealPlayhead;
/* Scrolls up or down until the track of a clip is in sight. */
- (void)revealTrackOfClipWithID:(NSString *)clipID;

/* Sets the color label on all selected clips. Pass nil or empty hex to clear. */

@end
