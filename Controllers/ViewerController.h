/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#import "VEViewerFrameView.h"

@protocol VEMediaEngine;
@class VEMediaAsset;
@class VEProject;
@class VEMediaDrop;
@class VETimeRange;

/* Posted by a ViewerController whenever playback starts or stops, however
 * that happened (its own buttons, a menu, a key, the end of the film). */
extern NSString * const VEViewerPlaybackStateDidChangeNotification;

@protocol ViewerControllerDelegate <NSObject>
@optional
/* Sent after the in/out range changed through Set In/Set Out so the
 * owner can refresh anything derived from the range (timeline adds,
 * inspector readouts). */
- (void)viewerDidChangeRange:(id)viewer;
/* User clicked the Add to Timeline button; viewer provides the current
 * source asset and in/out range. */
- (void)viewerDidRequestAddToTimeline:(id)viewer;
/* Media was dragged onto the picture and let go there. */
- (void)viewer:(id)viewer didAcceptDrop:(VEMediaDrop *)drop;
/* What a right click on the picture offers. */
- (NSMenu *)menuForPictureInViewer:(id)viewer;
/* Playback advanced to a new timeline position (called ~10x/s while
 * playing); lets the owner move the timeline playhead in sync. */
- (void)viewerDidChangePosition:(double)seconds;
@end

/* Owns the preview pane: frame display, transport controls, seeking,
 * volume, fullscreen toggle and the source-mode in/out range (SPEC 6/8/25).
 * Playback is a frame-pull loop: an NSTimer pulls every frame of the film
 * through renderFrameAtTime:. When that takes too long the picture gets
 * coarser, and only then are frames left out. */
@interface ViewerController : NSObject
{
@private
  id <VEMediaEngine> _engine;
  BOOL _ownsEngine;
}

@property (nonatomic, assign) id <ViewerControllerDelegate> delegate;

/* Root of the built UI; add this to the layout that should host the viewer. */
- (NSView *)view;

/* Installs the render engine. When never called the controller lazily
 * creates its own VEMLTEngine; injecting a shared instance lets the same
 * graph serve timeline playback later. */
- (void)setEngine:(id <VEMediaEngine>)engine;

/* Source mode (SPEC 8): previews one library asset and enables the in/out
 * range controls. */
- (void)showAsset:(VEMediaAsset *)asset;

/* Timeline mode (SPEC 25): shows the synchronized project timeline at the
 * given seconds; range controls are hidden in this mode, their row stays and
 * says that it is the film that is shown. */
- (void)showTimelineAtTime:(double)seconds;
/* The film was edited: shows its new length and what the picture at the
 * playhead looks like now. */
- (void)timelineDidChange;

/* Shows another picture for a moment, while something is dragged: one of
 * this project, or of the film for nil. Position and transport stay where
 * they are; showAgain brings back what was there. */
- (void)showForNow:(VEProject *)project atTime:(double)seconds;
- (void)showAgain;

/* Current in/out range in media seconds (source mode). */
- (double)inPoint;
- (double)outPoint;

/* Combined range object for convenience. */
- (VETimeRange *)currentInOutRange;

/* The part of the media marked with Set In and Set Out, also after the
 * viewer went on to something else; nil when all of it is meant. */
- (VETimeRange *)markedRangeForAsset:(VEMediaAsset *)asset;

/* Whether the viewer shows media from the library instead of the film. */
- (BOOL)showsAsset;

/* The points of the media that is shown, set at the playhead; again at the
 * same place takes one away. */
- (void)setInPointAction:(id)sender;
- (void)setOutPointAction:(id)sender;
- (BOOL)hasInOrOutPoint;
- (void)clearInAndOut;

/* Current asset being previewed in source mode. */
- (VEMediaAsset *)currentAsset;

/* Stops playback, leaves fullscreen and tears down the play timer; call
 * before releasing the controller so the runloop cannot resurrect it. */
- (void)shutdown;

/* Toggles between playing and paused states. */
- (void)togglePlayPause:(id)sender;

/* Plays (1), plays backward without sound (-1) or stops (0), like the L, J
 * and K keys. */
- (void)shuttle:(NSInteger)direction;

/* Shows the film on a window of its own that covers the screen, and
 * brings it back from there. */
- (void)toggleFullscreen:(id)sender;

/* Plays without sound, whatever the volume is set to, for as long as a
 * microphone would hear it. */
- (void)setMuted:(BOOL)muted;

/* YES while playback is running. */
- (BOOL)isPlaying;

/* Current playback/timeline position in seconds. */
- (double)position;

/* Renders the frame at the given timeline position and updates the display. */
- (void)renderAtPosition:(double)seconds;

/* Safe area overlay mode (Off/Broadcast/Standard). */
- (VESafeAreaMode)safeAreaMode;
- (void)setSafeAreaMode:(VESafeAreaMode)mode;

@end
