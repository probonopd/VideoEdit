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

@property (nonatomic, readonly) CGFloat rulerHeight;
@property (nonatomic, readonly) CGFloat mainRowHeight;
@property (nonatomic, readonly) CGFloat rowHeight;
@property (nonatomic, readonly) CGFloat trackGap;

/* Half-open width of the trim hit zones at clip edges, in pixels. */
@property (nonatomic, readonly) CGFloat trimHandleWidth;

+ (NSArray<NSNumber *> *)trackKindsTopToBottom;

- (CGFloat)rowHeightForKind:(VETrackKind)kind;

/* Returns the track kind below the divider at y, or VETrackKindMain if none.
 * A divider is the 4-pixel zone between tracks. */
- (VETrackKind)trackKindForDividerAtY:(CGFloat)y;

/* Y position of the divider below a track (top of the gap below the track row). */
- (CGFloat)dividerYForTrackKind:(VETrackKind)kind;

/* Flipped coordinates (y from the top of the track area, which starts at
 * y = 0; the ruler lives above and is not part of this space). */
- (CGFloat)yForTrackKind:(VETrackKind)kind;
- (CGFloat)trackAreaHeight;

- (CGFloat)xForTime:(double)time;
- (double)timeForX:(CGFloat)x;

- (NSRect)clipRectForClip:(VEClip *)clip inTrackKind:(VETrackKind)kind;
- (VETrackKind)trackKindAtY:(CGFloat)y;
- (double)timeAtPoint:(NSPoint)p outTrackKind:(VETrackKind *)outKind;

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

/* Zoom helpers: return the zoom level (pixelsPerSecond) needed to fit the
 * given clips or time range into the viewport, clamped to valid zoom range. */
- (double)zoomToFitAllWithClips:(NSArray<VEClip *> *)clips
                   viewportWidth:(CGFloat)viewportWidth;
- (double)zoomToRange:(double)duration
         viewportWidth:(CGFloat)viewportWidth;

@end
