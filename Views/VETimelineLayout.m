/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimelineLayout.h"

#import "VEClip.h"

static const CGFloat kRulerHeight = 26.0;
static const CGFloat kMainRowHeight = 60.0;
static const CGFloat kRowHeight = 46.0;
static const CGFloat kTrackGap = 3.0;
static const CGFloat kTrimHandleWidth = 6.0;
static const CGFloat kSnapScreenTolerance = 7.0;
static const CGFloat kContentMarginSeconds = 30.0;
static const CGFloat kMinPixelsPerSecond = 10.0;
static const CGFloat kMaxPixelsPerSecond = 1000.0;
static const CGFloat kMinTrackHeight = 30.0;
static const CGFloat kMaxTrackHeight = 300.0;

/* Standard tick steps in seconds; the ruler picks the smallest one whose
 * pixel distance stays above the label threshold. */
static const double kTickSteps[] = {
  0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 15.0, 30.0, 60.0, 120.0,
  300.0, 600.0, 1800.0, 3600.0
};
static const NSInteger kTickStepCount =
  (NSInteger) (sizeof(kTickSteps) / sizeof(kTickSteps[0]));

@implementation VETimelineLayout

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _pixelsPerSecond = 60.0;
      _gridInterval = 0.0;
      _minTrackHeight = kMinTrackHeight;
      _maxTrackHeight = kMaxTrackHeight;
    }
  return self;
}

- (void)dealloc
{
  [_timeline release];
  [super dealloc];
}

- (double)zoomLevel
{
  return _pixelsPerSecond;
}

- (void)setZoomLevel:(double)level
{
  _pixelsPerSecond = MAX(kMinPixelsPerSecond, MIN(kMaxPixelsPerSecond, level));
}

+ (NSArray<NSNumber *> *)trackKindsTopToBottom
{
  /* Screen order: overlay above the storyline, then main, music, titles
   * (the fixed order contract from VETimeline.h). */
  return @[ @(VETrackKindOverlay), @(VETrackKindMain),
            @(VETrackKindMusic), @(VETrackKindTitles) ];
}

- (CGFloat)rulerHeight
{
  return kRulerHeight;
}

- (CGFloat)mainRowHeight
{
  return kMainRowHeight;
}

- (CGFloat)rowHeight
{
  return kRowHeight;
}

- (CGFloat)trackGap
{
  return kTrackGap;
}

- (CGFloat)trimHandleWidth
{
  return kTrimHandleWidth;
}

- (CGFloat)rowHeightForKind:(VETrackKind)kind
{
  if (_timeline != nil)
    {
      VETrack *track = [_timeline trackForKind: kind];
      if (track != nil)
        return track.effectiveHeight;
    }
  return kind == VETrackKindMain ? kMainRowHeight : kRowHeight;
}

- (CGFloat)dividerYForTrackKind:(VETrackKind)kind
{
  CGFloat y = [self yForTrackKind:kind];
  return y + [self rowHeightForKind:kind] + kTrackGap * 0.5;
}

- (VETrackKind)trackKindForDividerAtY:(CGFloat)y
{
  CGFloat halfGap = kTrackGap * 0.5;
  for (NSNumber *boxed in [VETimelineLayout trackKindsTopToBottom])
    {
      VETrackKind k = (VETrackKind) boxed.integerValue;
      CGFloat divTop = [self dividerYForTrackKind:k] - halfGap;
      CGFloat divBottom = divTop + kTrackGap;
      if (y >= divTop && y <= divBottom)
        return k;
    }
  return VETrackKindMain;
}

- (CGFloat)yForTrackKind:(VETrackKind)kind
{
  /* Both timeline views are flipped, so y grows downwards from the top
   * edge of the track area; Overlay is the first row. */
  CGFloat y = 0.0;
  for (NSNumber *boxed in [VETimelineLayout trackKindsTopToBottom])
    {
      VETrackKind k = (VETrackKind) boxed.integerValue;
      if (k == kind)
        return y;
      y += [self rowHeightForKind:k] + kTrackGap;
    }
  return 0.0;
}

- (CGFloat)trackAreaHeight
{
  CGFloat total = 0.0;
  for (NSNumber *boxed in [VETimelineLayout trackKindsTopToBottom])
    total += [self rowHeightForKind:boxed.integerValue] + kTrackGap;
  return total;
}

- (CGFloat)xForTime:(double)time
{
  return (CGFloat) (time * _pixelsPerSecond);
}

- (double)timeForX:(CGFloat)x
{
  if (_pixelsPerSecond <= 0.0)
    return 0.0;
  return x / _pixelsPerSecond;
}

- (NSRect)clipRectForClip:(VEClip *)clip inTrackKind:(VETrackKind)kind
{
  CGFloat x = [self xForTime:clip.timelineStart];
  CGFloat w = [self xForTime:clip.timelineDuration];
  return NSMakeRect(x, [self yForTrackKind:kind],
                    MAX(w, 2.0), [self rowHeightForKind:kind]);
}

- (VETrackKind)trackKindAtY:(CGFloat)y
{
  for (NSNumber *boxed in [VETimelineLayout trackKindsTopToBottom])
    {
      VETrackKind k = (VETrackKind) boxed.integerValue;
      CGFloat rowY = [self yForTrackKind:k];
      if (y >= rowY && y < rowY + [self rowHeightForKind:k])
        return k;
    }
  return VETrackKindMain;
}

- (double)timeAtPoint:(NSPoint)p outTrackKind:(VETrackKind *)outKind
{
  if (outKind != NULL)
    *outKind = [self trackKindAtY:p.y];
  return [self timeForX:p.x];
}

- (NSSize)contentSizeForDuration:(double)duration
{
  double visible = duration + kContentMarginSeconds;
  return NSMakeSize([self xForTime:MAX(visible, 60.0)],
                    [self trackAreaHeight]);
}

- (CGFloat)scrollXToRevealTime:(double)time
                 viewportWidth:(CGFloat)viewportWidth
                  contentWidth:(CGFloat)contentWidth
{
  CGFloat x = [self xForTime:time];
  CGFloat target = x - viewportWidth / 2.0;
  CGFloat maxOffset = contentWidth - viewportWidth;
  if (target < 0.0)
    target = 0.0;
  if (maxOffset > 0.0 && target > maxOffset)
    target = maxOffset;
  return target;
}

- (double)snapToleranceSeconds
{
  return kSnapScreenTolerance / _pixelsPerSecond;
}

- (double)snappedTime:(double)time
           candidates:(NSArray<NSNumber *> *)candidates
{
  double tolerance = [self snapToleranceSeconds];
  double best = time;
  double bestDistance = tolerance;
  for (NSNumber *candidate in candidates)
    {
      double distance = fabs(candidate.doubleValue - time);
      if (distance <= bestDistance)
        {
          bestDistance = distance;
          best = candidate.doubleValue;
        }
    }
  if (_gridInterval > 0.0)
    {
      double nearestGrid = floor(time / _gridInterval) * _gridInterval;
      double nextGrid = nearestGrid + _gridInterval;
      double gridDist = MIN(fabs(time - nearestGrid), fabs(time - nextGrid));
      if (gridDist <= bestDistance)
        {
          bestDistance = gridDist;
          best = (gridDist < fabs(time - nearestGrid)) ? nearestGrid : nextGrid;
        }
    }
  return best;
}

- (double)rulerTickInterval
{
  /* Labels need roughly 60px so adjacent labels never collide; minor
   * ticks subdivide the chosen step into fifths where that stays sane. */
  for (NSInteger i = 0; i < kTickStepCount; i++)
    {
      if (kTickSteps[i] * _pixelsPerSecond >= 60.0)
        return kTickSteps[i];
    }
  return kTickSteps[kTickStepCount - 1];
}

- (double)zoomToFitAllWithClips:(NSArray<VEClip *> *)clips
                   viewportWidth:(CGFloat)viewportWidth
{
  if ([clips count] == 0 || viewportWidth <= 0.0)
    return _pixelsPerSecond;

  double minStart = DBL_MAX;
  double maxEnd = 0.0;
  for (VEClip *clip in clips)
    {
      if (clip.timelineStart < minStart)
        minStart = clip.timelineStart;
      if (clip.timelineEnd > maxEnd)
        maxEnd = clip.timelineEnd;
    }

  if (maxEnd <= minStart)
    return _pixelsPerSecond;

  double duration = maxEnd - minStart;
  return [self zoomToRange:duration viewportWidth:viewportWidth];
}

- (double)zoomToRange:(double)duration
         viewportWidth:(CGFloat)viewportWidth
{
  if (duration <= 0.0 || viewportWidth <= 0.0)
    return _pixelsPerSecond;

  double desired = viewportWidth / duration;
  return MAX(kMinPixelsPerSecond, MIN(kMaxPixelsPerSecond, desired));
}

@end
