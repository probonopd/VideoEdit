/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

#import "VETrack.h"
#import "VEEditingCommands.h"

@class VEClip;
@class VETimeline;

/* Pure time<->pixel geometry for the timeline (SPEC 34). No state, no
 * drawing: views and hit-testing both ask one layout instance so the ruler
 * and the track area can never drift apart. Deliberately AppKit-free
 * beyond NSGeometry so the math is testable headlessly. */
@interface VETimelineLayout : NSObject

@property (nonatomic, assign) double pixelsPerSecond;
@property (nonatomic, assign) double zoomLevel;
@property (nonatomic, assign) double gridInterval;
@property (nonatomic, assign) CGFloat minTrackHeight;
@property (nonatomic, assign) CGFloat maxTrackHeight;

/* Retained: the layout must not outlive the timeline. */
@property (nonatomic, retain) VETimeline *timeline;

/* Width of the track header column at the left edge; the film starts
 * behind it, so time zero is at x = headerWidth. */
@property (nonatomic, assign) CGFloat headerWidth;

@property (nonatomic, readonly) CGFloat rulerHeight;
@property (nonatomic, readonly) CGFloat mainRowHeight;
@property (nonatomic, readonly) CGFloat rowHeight;
@property (nonatomic, readonly) CGFloat trackGap;

/* Half-open width of the trim hit zones at clip edges, in pixels. */
@property (nonatomic, readonly) CGFloat trimHandleWidth;

/* One row per track, top to bottom in the timeline's display order; empty
 * without a timeline. */
- (NSArray<VETrack *> *)tracksTopToBottom;

- (CGFloat)rowHeightForTrack:(VETrack *)track;

/* The track whose divider (the gap below its row) contains y, or nil. */
- (VETrack *)trackForDividerAtY:(CGFloat)y;

/* Y position of the middle of the gap below a track's row. */
- (CGFloat)dividerYForTrack:(VETrack *)track;

/* The strip at the upper edge, which holds the ruler and the subtitles and
 * stays in sight while the rows scroll below it. */
- (CGFloat)pinnedHeight;

/* Flipped coordinates: y = 0 is the upper edge of the ruler, and the first
 * row begins at pinnedHeight. Raises NSInvalidArgumentException for a track
 * without a row. */
- (CGFloat)yForTrack:(VETrack *)track;
/* The pinned strip and every row. */
- (CGFloat)contentHeight;

/* The slim row of the subtitles between the ruler and the tracks, which is
 * there while the film has any. */
@property (nonatomic, assign) BOOL showsSubtitles;
- (CGFloat)subtitleRowHeight;

- (CGFloat)xForTime:(double)time;
- (double)timeForX:(CGFloat)x;

/* Pixels a duration covers; unlike xForTime: this is free of the header
 * offset, so it is what widths are measured with. */
- (CGFloat)widthForDuration:(double)duration;

- (NSRect)clipRectForClip:(VEClip *)clip inTrack:(VETrack *)track;

/* The track whose row contains y, or nil over gaps and outside the rows. */
- (VETrack *)trackAtY:(CGFloat)y;

/* Like trackAtY: but never nil while there are rows: a gap belongs to the
 * row above it and points beyond the rows clamp to the first or last row,
 * so drags always have a destination. */
- (VETrack *)trackNearestY:(CGFloat)y;

- (double)timeAtPoint:(NSPoint)p outTrack:(VETrack **)outTrack;

/* Whole document-view size for a given timeline duration, including a
 * right margin so the end of the project stays comfortably reachable. */
- (NSSize)contentSizeForDuration:(double)duration;

/* Horizontal scroll offset that centers the playhead when possible. */
- (CGFloat)scrollXToRevealTime:(double)time
                 viewportWidth:(CGFloat)viewportWidth
                  contentWidth:(CGFloat)contentWidth;

/* Snapping (SPEC 13): returns the candidate within tolerance of time,
 * or time itself when nothing matches. Tolerance derives from the zoom
 * level so it always corresponds to a fixed screen distance. */
- (double)snappedTime:(double)time
           candidates:(NSArray<NSNumber *> *)candidates;
- (double)snapToleranceSeconds;

/* Tick interval for the ruler at the current zoom: the smallest standard
 * interval whose label spacing stays readable. */
- (double)rulerTickInterval;

/* The zoom level (pixelsPerSecond) needed to fit so many seconds into the
 * viewport, clamped to the valid zoom range. */
- (double)zoomToRange:(double)duration
         viewportWidth:(CGFloat)viewportWidth;

@end
