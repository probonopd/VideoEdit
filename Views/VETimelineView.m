/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimelineView.h"

#if VE_SPEECH
#import "VETimelineView+Words.h"
#endif
#import "VETimeline.h"
#import "VENumberText.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VESubtitle.h"
#import "VETimelineMarker.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VEMediaAsset.h"
#import "VEWaveformStore.h"
#import "VEWaveformCache.h"
#import "VEClipWaveform.h"
#import "VEVoiceCache.h"
#import "VEMediaDrop.h"
#import "VEPreferences.h"
#import "VELook.h"

/* Drag state machine: MayMove arms on click, switches to Move after the
 * drag threshold, so a plain click never reads as an edit. */
typedef NS_ENUM(NSInteger, VEDragMode)
{
  VEDragModeNone = 0,
  VEDragModeMayMove = 1,
  VEDragModeMove = 2,
  VEDragModeTrim = 3,
  VEDragModeRubberBand = 4,
  VEDragModePlayhead = 5,
  VEDragModeTrackResize = 6,
  VEDragModeMarker = 7
};

static const double kDragThresholdPixels = 3.0;
static const double kMinPixelsPerSecond = 2.0;
static const double kMaxPixelsPerSecond = 1000.0;
static const double kZoomStep = 1.4;
static const CGFloat kMuteSoloButtonSize = 18.0;

static NSInteger VEShuttleDirectionOfKey(unichar key)
{
  return key == 'j' || key == 'J' ? -1 : key == 'l' || key == 'L' ? 1 : 0;
}

/* The buttons of a track's header, from left to right. */
typedef NS_ENUM(NSInteger, VETrackButton)
{
  VETrackButtonMute = 0,
  VETrackButtonSolo,
  VETrackButtonHide
};
static const CGFloat kTrackGap = 3.0;
static const CGFloat kFitMargin = 8.0;

/* Track and clip palette; muted rows, saturated clips, white selection
 * outlines so selected state survives every fill color. */
static NSColor *VETrackColor(VETrackKind kind)
{
  switch (kind)
    {
      case VETrackKindOverlay:
        return [NSColor colorWithCalibratedRed: 0.93 green: 0.93
                                          blue: 0.95 alpha: 1.0];
      case VETrackKindMain:
        return [NSColor colorWithCalibratedRed: 0.88 green: 0.91
                                          blue: 0.96 alpha: 1.0];
      case VETrackKindMusic:
        return [NSColor colorWithCalibratedRed: 0.88 green: 0.95
                                          blue: 0.89 alpha: 1.0];
      case VETrackKindTitles:
      default:
        return [NSColor colorWithCalibratedRed: 0.96 green: 0.94
                                          blue: 0.86 alpha: 1.0];
    }
}

static NSColor *VEClipColor(VETrackKind kind)
{
  switch (kind)
    {
      case VETrackKindOverlay:
        return [NSColor colorWithCalibratedRed: 0.55 green: 0.42
                                          blue: 0.72 alpha: 1.0];
      case VETrackKindMusic:
        return [NSColor colorWithCalibratedRed: 0.30 green: 0.58
                                          blue: 0.33 alpha: 1.0];
      case VETrackKindTitles:
        return [NSColor colorWithCalibratedRed: 0.78 green: 0.62
                                          blue: 0.14 alpha: 1.0];
      case VETrackKindMain:
      default:
        return [NSColor colorWithCalibratedRed: 0.27 green: 0.46
                                          blue: 0.71 alpha: 1.0];
    }
}

/* Shortens text with an ellipsis so clip labels never spill across the
 * whole timeline; drawing wraps otherwise. */
static NSString *VETruncatedText(NSString *text, CGFloat maxWidth,
                                 NSDictionary *attributes)
{
  if (text == nil || maxWidth <= 0.0)
    return @"";
  if ([text sizeWithAttributes: attributes].width <= maxWidth)
    return text;

  NSString *result = text;
  while ([result length] > 1)
    {
      result = [result substringToIndex: [result length] - 1];
      NSString *candidate =
        [result stringByAppendingString: @"\u2026"];
      if ([candidate sizeWithAttributes: attributes].width <= maxWidth)
        return candidate;
    }
  return @"";
}

NSString * const VETimelinePlayheadDidMoveNotification =
  @"VETimelinePlayheadDidMoveNotification";

@implementation VETimelineView
{
  VEDragMode _dragMode;
  NSPoint _dragStartPoint;
  NSPoint _dragCurrentPoint;

  NSMutableArray *_moveOrigins;   // dicts: id, trackID, start, duration
  NSString *_moveAnchorClipID;
  double _moveAnchorOriginalStart;
  double _moveGrabOffset;
  double _moveTargetTime;
  /* Tracks referenced during a drag are owned by the timeline, which
   * cannot change before the mouse is released. */
  VETrack *_moveDestTrack;

  NSString *_trimClipID;
  VETrimEdge _trimEdge;
  double _trimPreviewTime;

  NSRect _rubberBandRect;

  BOOL _dropActive;
  double _dropTime;
  VETrack *_dropTrack;

  NSString *_selectedMarkerID;
  NSString *_selectedSubtitleID;
  NSString *_dragMarkerID;
  double _dragMarkerTime;
  double _rulerMenuTime;
  double _inPoint;
  double _outPoint;

  /* The button that the keyboard is on, as [track ID, VETrackButton]. */
  NSArray *_focusedButton;

  VETrack *_resizeTrack;
  VETrack *_currentTrack;
  CGFloat _resizeStartY;
  CGFloat _resizeOriginalHeight;
  CGFloat _resizeCurrentHeight;

  NSMutableDictionary<NSString *, NSImage *> *_thumbnailCache;
  NSMutableDictionary<NSString *, VEPeaks *> *_waveforms;
}

@synthesize delegate = _delegate;
@synthesize layout = _layout;
@synthesize playheadTime = _playheadTime;
@synthesize missingFiles = _missingFiles;
@synthesize selectedClipIDs = _selectedClipIDs;
@synthesize snappingEnabled = _snappingEnabled;
@synthesize gridInterval = _gridInterval;
@synthesize currentTrack = _currentTrack;

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil)
    {
      _layout = [[VETimelineLayout alloc] init];
      _selectedClipIDs = [[NSArray alloc] init];
      _snappingEnabled = YES;
      _inPoint = _outPoint = NAN;
      _moveOrigins = [[NSMutableArray alloc] init];
      _thumbnailCache = [[NSMutableDictionary alloc] init];
      _waveforms = [[NSMutableDictionary alloc] init];
      [self registerForDraggedTypes: [VEMediaDrop pasteboardTypes]];
      [[NSNotificationCenter defaultCenter]
        addObserver: self
           selector: @selector(preferencesDidChange:)
               name: VEPreferencesDidChangeNotification
             object: nil];
      /* Another sound of a clip is there, or its waveform. */
      for (NSString *name in @[ VEVoiceCacheDidChangeNotification,
                                VEWaveformStoreDidReadSoundFileNotification ])
        [[NSNotificationCenter defaultCenter]
          addObserver: self
             selector: @selector(preferencesDidChange:)
                 name: name
               object: nil];
    }
  return self;
}

- (void)preferencesDidChange:(NSNotification *)notification
{
  (void)notification;
  [self setNeedsDisplay: YES];
}

- (NSFont *)clipLabelFont
{
  return [NSFont systemFontOfSize:
                   [[VEPreferences sharedPreferences] timelineTextSize]];
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [self unregisterDraggedTypes];
  [_project release];
  [_layout release];
  [_selectedClipIDs release];
  [_moveOrigins release];
  [_moveAnchorClipID release];
  [_trimClipID release];
  [_selectedMarkerID release];
  [_dragMarkerID release];
  [_currentTrack release];
  [_selectedSubtitleID release];
  [_thumbnailCache release];
  [_focusedButton release];
  [_waveforms release];
  [_missingFiles release];
#if VE_SPEECH
  [_speech release];
#endif
  [super dealloc];
}

- (BOOL)isFlipped
{
  return YES;                   // track rows are laid out top-down
}

/* Whoever comes back from the Mixer or another panel wants to go on working,
 * not to click once more for the window's sake. */
- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  (void)event;
  return YES;
}

- (BOOL)acceptsFirstResponder
{
  return YES;
}

/* The clip view resizes us per our autoresizing mask (none); re-sync the
 * width to the larger of viewport and content so a zoomed-out timeline
 * still fills the window and a zoomed-in one keeps its scroll range. */
- (void)resizeWithOldSuperviewSize:(NSSize)oldBoundsSize
{
  (void)oldBoundsSize;
  [super resizeWithOldSuperviewSize: oldBoundsSize];
  [self resizeToContent];
}

- (void)viewDidMoveToSuperview
{
  [super viewDidMoveToSuperview];
  /* The track names stay at the left edge while the film scrolls past, so
   * what was drawn before cannot be shifted along. */
  if ([[self superview] isKindOfClass: [NSClipView class]])
    {
      [(NSClipView *)[self superview] setCopiesOnScroll: NO];
      [[self superview] setPostsBoundsChangedNotifications: YES];
      [[NSNotificationCenter defaultCenter]
        addObserver: self
           selector: @selector(updateToolTips:)
               name: NSViewBoundsDidChangeNotification
             object: [self superview]];
    }
  [self resizeToContent];
}

#pragma mark - Data plumbing

- (VETimeline *)timeline
{
  return _project.timeline;
}

- (double)displayedDuration
{
  VETimeline *tl = [self timeline];
  return tl ? [tl totalDuration] : 0.0;
}

- (void)setProject:(VEProject *)project
{
  if (_project == project)
    return;
  [_project release];
  _project = [project retain];
  _layout.timeline = project.timeline;
  _layout.showsSubtitles = [project.subtitles count] > 0;
  self.selectedSubtitleID = nil;
  self.currentTrack = nil;
  [_thumbnailCache removeAllObjects];
  [self setNeedsDisplay: YES];
}

- (void)setSelectedClipIDs:(NSArray<NSString *> *)selectedClipIDs
{
  NSArray *previous = _selectedClipIDs;
  _selectedClipIDs = [selectedClipIDs copy];
  [previous release];
  if ([_selectedClipIDs count] > 0)
    self.selectedSubtitleID = nil;
  [self setNeedsDisplay: YES];
}

- (void)setPlayheadTime:(double)playheadTime
{
  /* Only where it was and where it is now: during playback it moves with
   * every frame. */
  [self setNeedsDisplayInRect: [self playheadStrip]];
  _playheadTime = MAX(0.0, MIN(playheadTime, [self displayedDuration]));
  [self setNeedsDisplayInRect: [self playheadStrip]];
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VETimelinePlayheadDidMoveNotification object: self];
}

- (double)inPoint
{
  return _inPoint;
}

- (void)setInPoint:(double)time
{
  _inPoint = time;
  [self updateToolTips: nil];
  [self setNeedsDisplay: YES];
}

- (double)outPoint
{
  return _outPoint;
}

- (void)setOutPoint:(double)time
{
  _outPoint = time;
  [self updateToolTips: nil];
  [self setNeedsDisplay: YES];
}

- (VETimeRange *)markedRange
{
  if (isnan(_inPoint) && isnan(_outPoint))
    return nil;
  double film = [[self timeline] totalDuration];
  double start = isnan(_inPoint) ? 0.0 : _inPoint;
  double end = isnan(_outPoint) ? film : MIN(_outPoint, film);
  return end > start ? [VETimeRange rangeWithStartTime: start
                                              duration: end - start] : nil;
}

- (void)setSnappingEnabled:(BOOL)snappingEnabled
{
  _snappingEnabled = snappingEnabled;
  [self setNeedsDisplay: YES];
}

- (void)setGridInterval:(double)gridInterval
{
  _gridInterval = gridInterval;
  [self setNeedsDisplay: YES];
}

- (void)setCurrentTrack:(VETrack *)track
{
  if (_currentTrack == track)
    return;
  [_currentTrack release];
  _currentTrack = [track retain];
  [self setNeedsDisplay: YES];
}

- (void)reloadData
{
  if (_layout == nil || _project == nil)
    return;

  VETimeline *tl = [self timeline];
  if (tl == nil)
    return;

  /* The model may have been replaced wholesale by an open operation, so
   * silently drop selection entries that no longer resolve. */
  NSMutableArray *kept = [NSMutableArray array];
  for (NSString *clipID in _selectedClipIDs)
    if ([tl clipWithID: clipID] != nil)
      [kept addObject: clipID];
  self.selectedClipIDs = kept;
  if (_currentTrack != nil
      && [tl.tracks indexOfObjectIdenticalTo: _currentTrack] == NSNotFound)
    self.currentTrack = nil;
  [self reloadSubtitles];
}

- (void)reloadSubtitles
{
  _layout.showsSubtitles = [_project.subtitles count] > 0;
  if (_selectedSubtitleID != nil && [self selectedSubtitle] == nil)
    self.selectedSubtitleID = nil;
  [self resizeToContent];
  [self updateToolTips: nil];
  [self setNeedsDisplay: YES];
}

- (void)setMissingFiles:(NSDictionary<NSString *, NSString *> *)missingFiles
{
  if ([_missingFiles ?: @{} isEqual: missingFiles ?: @{}])
    return;
  [_missingFiles release];
  _missingFiles = [missingFiles copy];
  [self updateToolTips: nil];
  [self setNeedsDisplay: YES];
}

/* The places that have a tooltip: the buttons of the tracks, which stay at
 * the left edge of what is visible, and the clips without their file. */
- (void)updateToolTips:(NSNotification *)notification
{
  (void)notification;
  [self removeAllToolTips];
  if (NSHeight([self subtitleRow]) > 0.0)
    [self addToolTipRect: [self subtitleRow] owner: self userData: NULL];
  if (!NSIsEmptyRect([self markedRangeRect]))
    [self addToolTipRect: NSIntersectionRect([self markedRangeRect],
                                             [self filmRect])
                   owner: self userData: NULL];
  for (VETrack *track in [_layout tracksTopToBottom])
    {
      [self addToolTipRect: [self muteButtonRectForTrack: track]
                     owner: self userData: NULL];
      [self addToolTipRect: [self soloButtonRectForTrack: track]
                     owner: self userData: NULL];
      [self addToolTipRect: [self hideButtonRectForTrack: track]
                     owner: self userData: NULL];
      for (VEClip *clip in track.clips)
        if (_missingFiles[clip.uniqueID] != nil || clip.enhancesVoice)
          [self addToolTipRect:
                  NSIntersectionRect([_layout clipRectForClip: clip
                                                      inTrack: track],
                                     [self filmRect])
                         owner: self userData: NULL];
    }
}

/* What is visible of the film, right of the track headers. */
- (NSRect)filmRect
{
  NSRect film = [self visibleRect];
  film.origin.x += [self headerWidth];
  film.size.width = MAX(0.0, film.size.width - [self headerWidth]);
  return film;
}

- (NSString *)view:(NSView *)view
  stringForToolTip:(NSToolTipTag)tag
             point:(NSPoint)point
          userData:(void *)data
{
  (void)view;
  (void)tag;
  (void)data;
  if ([self isMuteButtonAtPoint: point outTrack: NULL])
    return _(@"Mute: silences this track, in the exported film too");
  if ([self isSoloButtonAtPoint: point outTrack: NULL])
    return _(@"Solo: only this track and others set to solo are heard");
  if ([self isHideButtonAtPoint: point outTrack: NULL])
    return _(@"Hide: leaves the pictures and titles of this track out, in "
             @"the exported film too");
  if (NSPointInRect(point, [self markedRangeRect]))
    return _(@"The range from the In point to the Out point. Ripple Delete "
             @"Range and Lift Range in the Timeline menu take it out of all "
             @"tracks.");
  VESubtitle *subtitle = [self subtitleAtPoint: point];
  if (subtitle != nil)
    return subtitle.text;
  for (VETrack *track in [_layout tracksTopToBottom])
    for (VEClip *clip in track.clips)
      if (NSPointInRect(point, [self voiceBadgeRectForClip: clip
                                                   inTrack: track]))
        return _(@"Enhance Voice is on: noise is taken out and quiet and "
                 @"loud words are brought closer together. Clip > Volume "
                 @"> Enhance Voice switches it off.");
      else if (_missingFiles[clip.uniqueID] != nil
               && NSPointInRect(point, [_layout clipRectForClip: clip
                                                        inTrack: track]))
        return [NSString stringWithFormat:
          _(@"The file of this clip is missing: %@. Choose Locate Missing "
            @"Media in the Clip menu to show where it is now."),
          _missingFiles[clip.uniqueID]];
  return nil;
}

/* Grows the view to its natural content width (duration * zoom) so the
 * enclosing scroll view gains a scrollable range. Never shrinks below
 * the viewport: zoomed-out timelines should still fill the window. */
- (void)resizeToContent
{
  NSScrollView *scrollView = nil;
  NSView *v = self.superview;
  while (v != nil && scrollView == nil)
    {
      if ([v isKindOfClass: [NSScrollView class]])
        scrollView = (NSScrollView *) v;
      v = v.superview;
    }
  if (scrollView == nil)
    {
      /* Bare view (tests, or before window assembly): keep whatever the
       * caller set and let drawing clip naturally. */
      return;
    }

  NSSize contentSize = [_layout contentSizeForDuration: self.displayedDuration];
  CGFloat viewportWidth = scrollView.contentView.frame.size.width;
  /* The ruler and every track row: added tracks make the view taller and
   * the scroll view scrolls vertically. */
  NSSize newSize = NSMakeSize(MAX(contentSize.width, viewportWidth),
                              contentSize.height);
  /* Under a fractional scale factor the clip view is a fraction of a point
   * shorter than the rows it was sized for; scrolling for that fraction
   * would only add a scroller and a layout pass. */
  CGFloat viewportHeight = scrollView.contentView.frame.size.height;
  if (newSize.height > viewportHeight && newSize.height - viewportHeight < 1.0)
    newSize.height = viewportHeight;
  /* Only rounding noise counts as unchanged: a scale factor makes real
   * differences of a fraction of a point. */
  if (fabs(newSize.width - self.frame.size.width) < 0.01
      && fabs(newSize.height - self.frame.size.height) < 0.01)
    return;

  [self setFrameSize: newSize];
  [scrollView reflectScrolledClipView: scrollView.contentView];
}

#pragma mark - Zoom

- (void)zoomIn
{
  _layout.pixelsPerSecond = MIN(kMaxPixelsPerSecond,
                                _layout.pixelsPerSecond * kZoomStep);
  [self reloadData];
  if (_delegate
      && [_delegate respondsToSelector: @selector(timelineViewDidZoom:)])
    [_delegate timelineViewDidZoom: self];
}

- (void)zoomOut
{
  _layout.pixelsPerSecond = MAX(kMinPixelsPerSecond,
                                _layout.pixelsPerSecond / kZoomStep);
  [self reloadData];
  if (_delegate
      && [_delegate respondsToSelector: @selector(timelineViewDidZoom:)])
    [_delegate timelineViewDidZoom: self];
}

- (void)zoomToFit
{
  NSScrollView *scrollView = nil;
  NSView *v = self.superview;
  while (v != nil && scrollView == nil)
    {
      if ([v isKindOfClass: [NSScrollView class]])
        scrollView = (NSScrollView *) v;
      v = v.superview;
    }
  if (scrollView == nil)
    return;

  double duration = [self displayedDuration];
  if (duration <= 0.0)
    return;

  CGFloat viewportWidth = scrollView.contentView.frame.size.width;
  CGFloat contentWidth = self.frame.size.width;
  if (contentWidth <= 0.0)
    return;

  CGFloat desiredPixelsPerSecond =
    (viewportWidth - _layout.headerWidth) / duration;
  _layout.pixelsPerSecond = MAX(kMinPixelsPerSecond,
                                 MIN(kMaxPixelsPerSecond,
                                     desiredPixelsPerSecond));
  [self reloadData];
  if (_delegate
      && [_delegate respondsToSelector: @selector(timelineViewDidZoom:)])
    [_delegate timelineViewDidZoom: self];
}

- (void)zoomToFitAll
{
  NSScrollView *scrollView = nil;
  NSView *v = self.superview;
  while (v != nil && scrollView == nil)
    {
      if ([v isKindOfClass: [NSScrollView class]])
        scrollView = (NSScrollView *) v;
      v = v.superview;
    }
  if (scrollView == nil)
    return;

  /* The track names take their part of the width, and the end of the film
   * should not stick to the edge. */
  CGFloat viewportWidth = scrollView.contentView.frame.size.width
    - _layout.headerWidth - kFitMargin;
  double newPPS = [_layout zoomToRange: [[self timeline] totalDuration]
                         viewportWidth: viewportWidth];
  if (fabs(_layout.pixelsPerSecond - newPPS) > 1e-9)
    {
      _layout.pixelsPerSecond = newPPS;
      [self reloadData];
      if (_delegate
          && [_delegate respondsToSelector: @selector(timelineViewDidZoom:)])
        [_delegate timelineViewDidZoom: self];
    }
}

- (void)zoomToSelection
{
  NSArray<NSString *> *selected = self.selectedClipIDs;
  if ([selected count] == 0)
    return;

  NSScrollView *scrollView = nil;
  NSView *v = self.superview;
  while (v != nil && scrollView == nil)
    {
      if ([v isKindOfClass: [NSScrollView class]])
        scrollView = (NSScrollView *) v;
      v = v.superview;
    }
  if (scrollView == nil)
    return;

  CGFloat viewportWidth = scrollView.contentView.frame.size.width;
  double minStart = DBL_MAX;
  double maxEnd = 0.0;

  for (NSString *clipID in selected)
    {
      VEClip *clip = [[self timeline] clipWithID:clipID];
      if (clip == nil)
        continue;
      if (clip.timelineStart < minStart)
        minStart = clip.timelineStart;
      if (clip.timelineEnd > maxEnd)
        maxEnd = clip.timelineEnd;
    }

  if (maxEnd <= minStart)
    return;

  double duration = maxEnd - minStart;
  double newPPS = [_layout zoomToRange:duration viewportWidth:viewportWidth];
  if (fabs(_layout.pixelsPerSecond - newPPS) > 1e-9)
    {
      _layout.pixelsPerSecond = newPPS;
      [self reloadData];
      if (_delegate
          && [_delegate respondsToSelector: @selector(timelineViewDidZoom:)])
        [_delegate timelineViewDidZoom: self];
    }
}

- (void)gotoNextEditPoint
{
  VETimeline *tl = [self timeline];
  if (tl == nil)
    return;
  double nextTime = 0.0;
  BOOL found = NO;
  for (VEClip *clip in [tl allClips])
    {
      if (clip.timelineStart > _playheadTime + 1e-6)
        {
          if (!found || clip.timelineStart < nextTime)
            {
              nextTime = clip.timelineStart;
              found = YES;
            }
        }
      if (clip.timelineEnd > _playheadTime + 1e-6)
        {
          if (!found || clip.timelineEnd < nextTime)
            {
              nextTime = clip.timelineEnd;
              found = YES;
            }
        }
    }
  if (found)
    {
      self.playheadTime = nextTime;
      [self notifyPlayheadMovedByUser];
    }
}

- (void)gotoPreviousEditPoint
{
  VETimeline *tl = [self timeline];
  if (tl == nil)
    return;
  double prevTime = 0.0;
  BOOL found = NO;
  for (VEClip *clip in [tl allClips])
    {
      if (clip.timelineEnd < _playheadTime - 1e-6)
        {
          if (!found || clip.timelineEnd > prevTime)
            {
              prevTime = clip.timelineEnd;
              found = YES;
            }
        }
      if (clip.timelineStart < _playheadTime - 1e-6)
        {
          if (!found || clip.timelineStart > prevTime)
            {
              prevTime = clip.timelineStart;
              found = YES;
            }
        }
    }
  if (found)
    {
      self.playheadTime = prevTime;
      [self notifyPlayheadMovedByUser];
    }
}

- (void)revealPlayhead
{
  NSScrollView *scrollView = nil;
  NSView *v = self.superview;
  while (v != nil && scrollView == nil)
    {
      if ([v isKindOfClass: [NSScrollView class]])
        scrollView = (NSScrollView *) v;
      v = v.superview;
    }
  if (scrollView == nil)
    return;

  CGFloat viewportWidth = scrollView.contentView.frame.size.width;
  CGFloat x = [_layout scrollXToRevealTime: _playheadTime
                             viewportWidth: viewportWidth
                              contentWidth: self.frame.size.width];
  [[scrollView contentView] scrollToPoint:
    NSMakePoint(x, NSMinY([[scrollView contentView] bounds]))];
  [scrollView reflectScrolledClipView: scrollView.contentView];
}

- (void)revealTrackOfClipWithID:(NSString *)clipID
{
  [self revealTrack: [[self timeline] trackContainingClipID: clipID]];
}

- (void)revealTrack:(VETrack *)track
{
  NSClipView *clipView = [[self enclosingScrollView] contentView];
  if (track == nil || clipView == nil)
    return;
  NSRect seen = [clipView bounds];
  CGFloat top = [_layout yForTrack: track];
  CGFloat bottom = top + [_layout rowHeightForTrack: track];
  CGFloat y = MIN(NSMinY(seen), top - [_layout pinnedHeight]);
  if (bottom > y + NSHeight(seen))
    y = bottom - NSHeight(seen);
  if (y == NSMinY(seen))
    return;
  [clipView scrollToPoint: NSMakePoint(NSMinX(seen), y)];
  [[self enclosingScrollView] reflectScrolledClipView: clipView];
  [self setNeedsDisplay: YES];
}

- (void)navigateToNextMatch
{
  if (_foundClipIDs == nil || [_foundClipIDs count] == 0)
    return;
  _currentFoundClipIndex = (_currentFoundClipIndex + 1) % [_foundClipIDs count];
  [self selectCurrentFoundClip];
}

- (void)navigateToPreviousMatch
{
  if (_foundClipIDs == nil || [_foundClipIDs count] == 0)
    return;
  NSInteger count = [_foundClipIDs count];
  _currentFoundClipIndex = (_currentFoundClipIndex - 1 + count) % count;
  [self selectCurrentFoundClip];
}

- (void)selectCurrentFoundClip
{
  if (_foundClipIDs == nil || [_foundClipIDs count] == 0)
    return;
  if (_currentFoundClipIndex < 0 || _currentFoundClipIndex >= (NSInteger)[_foundClipIDs count])
    return;

  NSString *clipID = _foundClipIDs[_currentFoundClipIndex];
  self.selectedClipIDs = @[ clipID ];
  [self notifySelectionChanged];

  VEClip *clip = [[self timeline] clipWithID: clipID];
  if (clip != nil)
    {
      double centerTime = (clip.timelineStart + clip.timelineEnd) / 2.0;
      [self scrollToTime: centerTime];
    }
  [self setNeedsDisplay: YES];
}

- (void)scrollToTime:(double)time
{
  NSScrollView *scrollView = nil;
  NSView *v = self.superview;
  while (v != nil && scrollView == nil)
    {
      if ([v isKindOfClass: [NSScrollView class]])
        scrollView = (NSScrollView *) v;
      v = v.superview;
    }
  if (scrollView == nil)
    return;

  CGFloat viewportWidth = scrollView.contentView.frame.size.width;
  CGFloat x = [_layout scrollXToRevealTime: time
                             viewportWidth: viewportWidth
                              contentWidth: self.frame.size.width];
  [[scrollView contentView] scrollToPoint:
    NSMakePoint(x, NSMinY([[scrollView contentView] bounds]))];
  [scrollView reflectScrolledClipView: scrollView.contentView];
}

- (void)clearSearchResults
{
  self.foundClipIDs = @[];
  _currentFoundClipIndex = 0;
}

#pragma mark - Selection

- (void)selectAllClips
{
  NSMutableArray *all = [NSMutableArray array];
  for (VEClip *clip in [[self timeline] allClips])
    [all addObject: clip.uniqueID];
  self.selectedClipIDs = all;
}

- (void)deselectAll
{
  self.selectedClipIDs = @[];
}

- (NSArray<VEClip *> *)selectedClips
{
  NSMutableArray *clips = [NSMutableArray array];
  for (NSString *clipID in _selectedClipIDs)
    {
      VEClip *clip = [[self timeline] clipWithID: clipID];
      if (clip != nil)
        [clips addObject: clip];
    }
  return clips;
}

- (VEClip *)firstSelectedClip
{
  for (NSString *clipID in _selectedClipIDs)
    {
      VEClip *clip = [[self timeline] clipWithID: clipID];
      if (clip != nil)
        return clip;
    }
  return nil;
}

#pragma mark - Hit testing

- (VEClip *)clipAtPoint:(NSPoint)p outTrack:(VETrack **)outTrack
{
  VETrack *track = p.y >= [self rowsTop]
    ? [_layout trackAtY: p.y] : nil;
  if (outTrack != NULL)
    *outTrack = track;
  if (track == nil)
    return nil;

  NSArray<VEClip *> *clips = track.clips;
  for (NSInteger i = (NSInteger) [clips count] - 1; i >= 0; i--)
    {
      VEClip *clip = clips[i];
      NSRect rect = [_layout clipRectForClip: clip inTrack: track];
      if (NSPointInRect(p, rect))
        return clip;
    }
  return nil;
}

/* Trim handles win over clip bodies only within the handle width. On the
 * main storyline adjacent clips share an edge, so the nearest edge wins -
 * which is exactly the direct-manipulation behavior SPEC 12 asks for. */
- (VETrimEdge)trimEdgeAtPoint:(NSPoint)p
                   insideClip:(VEClip *)clip
                      inTrack:(VETrack *)track
                 outHitOnEdge:(BOOL *)outHit
{
  NSRect rect = [_layout clipRectForClip: clip inTrack: track];
  CGFloat handle = _layout.trimHandleWidth;
  double distanceToLeft = fabs(p.x - rect.origin.x);
  double distanceToRight = fabs(NSMaxX(rect) - p.x);

  *outHit = NO;
  if (distanceToLeft <= handle && distanceToLeft <= distanceToRight)
    {
      *outHit = YES;
      return VETrimEdgeLeft;
    }
  if (distanceToRight <= handle)
    {
      *outHit = YES;
      return VETrimEdgeRight;
    }
  return VETrimEdgeRight;
}

- (VETrack *)trackForDividerAtPoint:(NSPoint)p
{
  CGFloat left = NSMinX([self visibleRect]);
  if (p.x < left || p.x > left + _layout.headerWidth)
    return nil;
  return [_layout trackForDividerAtY:p.y];
}

#pragma mark - Snapping

- (NSArray<NSNumber *> *)snapCandidatesExcludingClipIDs:
  (NSArray<NSString *> *)excluded
{
  NSMutableArray *candidates = [NSMutableArray array];
  [candidates addObject: @0.0];
  [candidates addObject: @(_playheadTime)];
  for (VEClip *clip in [[self timeline] allClips])
    {
      if ([excluded containsObject: clip.uniqueID])
        continue;
      [candidates addObject: @(clip.timelineStart)];
      [candidates addObject: @(clip.timelineEnd)];
    }
  /* Markers are put down to cut against, so edges snap to them too. */
  for (VETimelineMarker *marker in [[self timeline] markers])
    [candidates addObject: @(marker.time)];
  return candidates;
}

- (double)snappedTime:(double)time excluding:(NSArray<NSString *> *)excluded
{
  if (!_snappingEnabled)
    return MAX(time, 0.0);
  return MAX([_layout snappedTime: time
                       candidates: [self snapCandidatesExcludingClipIDs:
                                             excluded]], 0.0);
}

#pragma mark - Track headers

/* With more tracks than there is room for, the rows scroll below it. */
- (NSRect)rulerRect
{
  return NSMakeRect(0.0, MAX(0.0, NSMinY([self visibleRect])),
                    NSWidth([self bounds]), [_layout rulerHeight]);
}

- (CGFloat)rowsTop
{
  return NSMinY([self rulerRect]) + [_layout pinnedHeight];
}

- (NSRect)subtitleRow
{
  return NSMakeRect(0.0, NSMaxY([self rulerRect]), NSWidth([self bounds]),
                    [_layout subtitleRowHeight]);
}

/* The headers keep their place at the left edge while the film scrolls
 * past them, so they are laid out against the visible area and drawn
 * last, on top of everything else. */
- (CGFloat)headerWidth
{
  return _layout.headerWidth;
}

- (NSRect)headerRectForTrack:(VETrack *)track
{
  return NSMakeRect(NSMinX([self visibleRect]), [_layout yForTrack: track],
                    [self headerWidth], track.effectiveHeight);
}

/* Titles make no sound and music has no pictures. */
- (NSArray<NSNumber *> *)buttonsOfTrack:(VETrack *)track
{
  NSMutableArray<NSNumber *> *buttons = [NSMutableArray array];
  if (track.kind != VETrackKindTitles)
    {
      [buttons addObject: @(VETrackButtonMute)];
      [buttons addObject: @(VETrackButtonSolo)];
    }
  if (track.mediaType == VETrackMediaTypeVideo)
    {
      [buttons addObject: @(VETrackButtonHide)];
    }
  return buttons;
}

/* Empty for a button that the track does not have. */
- (NSRect)rectOfButton:(VETrackButton)button forTrack:(VETrack *)track
{
  NSUInteger place = [[self buttonsOfTrack: track] indexOfObject: @(button)];
  if (place == NSNotFound)
    return NSZeroRect;
  NSRect header = [self headerRectForTrack: track];
  return NSMakeRect(NSMinX(header) + 8 + place * (kMuteSoloButtonSize + 5),
                    NSMaxY(header) - kMuteSoloButtonSize - 5,
                    kMuteSoloButtonSize, kMuteSoloButtonSize);
}

- (NSRect)muteButtonRectForTrack:(VETrack *)track
{
  return [self rectOfButton: VETrackButtonMute forTrack: track];
}

- (NSRect)soloButtonRectForTrack:(VETrack *)track
{
  return [self rectOfButton: VETrackButtonSolo forTrack: track];
}

- (NSRect)hideButtonRectForTrack:(VETrack *)track
{
  return [self rectOfButton: VETrackButtonHide forTrack: track];
}

/* All buttons from top to bottom, in the order that Tab takes. */
- (NSArray<NSArray *> *)trackButtons
{
  NSMutableArray *buttons = [NSMutableArray array];
  for (VETrack *track in [_layout tracksTopToBottom])
    for (NSNumber *button in [self buttonsOfTrack: track])
      [buttons addObject: @[ track.uniqueID, button ]];
  return buttons;
}

- (void)focusTrackButton:(NSArray *)button
{
  if (button == _focusedButton || [button isEqual: _focusedButton])
    return;
  [_focusedButton release];
  _focusedButton = [button copy];
  if (button != nil)
    [self revealTrack: [[self timeline] trackWithID: button[0]]];
  [self setNeedsDisplay: YES];
}

/* Tab goes from the film to the buttons of the tracks one after the other,
 * then on to the next view; back is the same the other way round. */
- (void)moveFocusBack:(BOOL)back
{
  NSArray *buttons = [self trackButtons];
  NSInteger count = [buttons count];
  NSInteger index = _focusedButton == nil ? -1
    : (NSInteger)[buttons indexOfObject: _focusedButton];
  index = back ? index - 1 : index + 1;
  if (index >= 0 && index < count)
    [self focusTrackButton: buttons[index]];
  else if (index == -1)
    [self focusTrackButton: nil];
  else
    [self leaveForNextView: !back];
}

- (void)leaveForNextView:(BOOL)next
{
  NSWindow *window = [self window];
  NSView *other = next ? [self nextValidKeyView] : [self previousValidKeyView];
  [self focusTrackButton: nil];
  [window makeFirstResponder: other == self ? nil : other];
}

- (void)pressFocusedTrackButton
{
  [self press: [_focusedButton[1] integerValue]
      ofTrack: [[self timeline] trackWithID: _focusedButton[0]]];
}

- (BOOL)resignFirstResponder
{
  [self focusTrackButton: nil];
  return [super resignFirstResponder];
}

- (BOOL)isPointInHeaderColumn:(NSPoint)p
{
  CGFloat left = NSMinX([self visibleRect]);
  return p.x >= left && p.x < left + [self headerWidth]
         && p.y >= [self rowsTop];
}

- (BOOL)isMuteButtonAtPoint:(NSPoint)p outTrack:(VETrack **)outTrack
{
  return [self is: VETrackButtonMute atPoint: p outTrack: outTrack];
}

- (BOOL)isSoloButtonAtPoint:(NSPoint)p outTrack:(VETrack **)outTrack
{
  return [self is: VETrackButtonSolo atPoint: p outTrack: outTrack];
}

- (BOOL)isHideButtonAtPoint:(NSPoint)p outTrack:(VETrack **)outTrack
{
  return [self is: VETrackButtonHide atPoint: p outTrack: outTrack];
}

- (BOOL)is:(VETrackButton)button
   atPoint:(NSPoint)p
  outTrack:(VETrack **)outTrack
{
  for (VETrack *track in [_layout tracksTopToBottom])
    {
      if (NSPointInRect(p, [self rectOfButton: button forTrack: track]))
        {
          if (outTrack != NULL)
            *outTrack = track;
          return YES;
        }
    }
  return NO;
}

- (void)press:(VETrackButton)button ofTrack:(VETrack *)track
{
  switch (button)
    {
      case VETrackButtonMute:
        [self toggleMuteForTrack: track];
        break;
      case VETrackButtonSolo:
        [self toggleSoloForTrack: track];
        break;
      case VETrackButtonHide:
        [self toggleHiddenForTrack: track];
        break;
    }
}

- (void)toggleMuteForTrack:(VETrack *)track
{
  if ([_delegate respondsToSelector:
        @selector(timelineView:requestMute:ofTrackWithID:)])
    [_delegate timelineView: self
                requestMute: !track.muted
              ofTrackWithID: track.uniqueID];
}

- (void)toggleSoloForTrack:(VETrack *)track
{
  if ([_delegate respondsToSelector:
        @selector(timelineView:requestSolo:ofTrackWithID:)])
    [_delegate timelineView: self
                requestSolo: !track.soloed
              ofTrackWithID: track.uniqueID];
}

- (void)toggleHiddenForTrack:(VETrack *)track
{
  if ([_delegate respondsToSelector:
        @selector(timelineView:requestHidden:ofTrackWithID:)])
    [_delegate timelineView: self
              requestHidden: !track.hidden
              ofTrackWithID: track.uniqueID];
}

#pragma mark - Mouse handling

- (void)mouseDown:(NSEvent *)event
{
  [[self window] makeFirstResponder: self];
  [self focusTrackButton: nil];

  NSPoint p = [self convertPoint: event.locationInWindow fromView: nil];
  _dragStartPoint = p;
  _dragCurrentPoint = p;
  _dragMode = VEDragModeNone;
  [self invalidateCursorRectsForActiveCursor];

  if ([self isPointInHeaderColumn: p])
    {
      VETrack *buttonTrack = nil;
      for (VETrackButton button = VETrackButtonMute;
           button <= VETrackButtonHide; button++)
        {
          if ([self is: button atPoint: p outTrack: &buttonTrack])
            {
              [self press: button ofTrack: buttonTrack];
              return;
            }
        }
      VETrack *dividerTrack = [self trackForDividerAtPoint: p];
      if (dividerTrack == nil)
        {
          /* Selecting the track the Timeline menu acts on. */
          VETrack *headerTrack = [_layout trackAtY: p.y];
          if (headerTrack != nil)
            {
              self.currentTrack = headerTrack;
              [self setNeedsDisplay: YES];
            }
          return;
        }
        {
          _dragMode = VEDragModeTrackResize;
          _resizeTrack = dividerTrack;
          _resizeStartY = p.y;
          _resizeOriginalHeight = dividerTrack.effectiveHeight;
          _resizeCurrentHeight = _resizeOriginalHeight;
          [[NSCursor resizeUpDownCursor] set];
          [self setNeedsDisplay: YES];
          return;
        }
    }

  if (NSPointInRect(p, [self subtitleRow]))
    {
      [self clickOnSubtitles: event at: p];
      return;
    }

  VETrack *track = nil;
  VEClip *clip = [self clipAtPoint: p outTrack: &track];
  if (track != nil)
    self.currentTrack = track;
  BOOL extend = (event.modifierFlags & (NSShiftKeyMask | NSCommandKeyMask))
                != 0;

  if (clip != nil && !extend
      && NSPointInRect(p, [self speedBadgeRectForClip: clip inTrack: track])
      && [_delegate respondsToSelector: @selector(speedMenuForTimelineView:)])
    {
      [self selectClipForMenu: clip];
      [NSMenu popUpContextMenu: [_delegate speedMenuForTimelineView: self]
                     withEvent: event
                       forView: self];
      return;
    }

  if (clip != nil && event.clickCount == 2 && [clip isTitleClip])
    {
      if (![_selectedClipIDs containsObject: clip.uniqueID])
        {
          self.selectedClipIDs = @[ clip.uniqueID ];
          [self notifySelectionChanged];
        }
      if (_delegate
          && [_delegate respondsToSelector:
                @selector(timelineView:didDoubleClickTitleClipWithID:)])
        [_delegate timelineView: self
            didDoubleClickTitleClipWithID: clip.uniqueID];
      return;
    }

  if (clip == nil)
    {
      if (p.y < NSMaxY([self rulerRect]))
        {
          NSString *markerID = [self markerIDAtPoint: p];
          if (markerID != nil)
            {
              self.selectedMarkerID = markerID;
              if (event.clickCount >= 2)
                {
                  if ([_delegate respondsToSelector:
                        @selector(timelineView:requestRenameMarkerWithID:)])
                    [_delegate timelineView: self
                  requestRenameMarkerWithID: markerID];
                  return;
                }
              [_dragMarkerID release];
              _dragMarkerID = [markerID retain];
              _dragMarkerTime = [[self timeline] markerWithID: markerID].time;
              _dragMode = VEDragModeMarker;
              [self setNeedsDisplay: YES];
              return;
            }
          if (_selectedMarkerID != nil)
            self.selectedMarkerID = nil;
          double t = [self frameTimeNearest: [_layout timeForX: p.x]];
          self.playheadTime = t;
          [self notifyPlayheadMovedByUser];
          _dragMode = VEDragModePlayhead;
          return;
        }
      /* Whoever shows the selection (the inspector) must learn that it
       * is gone; an empty click on an empty selection changes nothing. */
      self.selectedSubtitleID = nil;
      if (!extend && [_selectedClipIDs count] > 0)
        {
          [self deselectAll];
          [self notifySelectionChanged];
        }
      _rubberBandRect = NSMakeRect(p.x, p.y, 0, 0);
      _dragMode = VEDragModeRubberBand;
      [self setNeedsDisplay: YES];
      return;
    }

  BOOL hitEdge = NO;
  VETrimEdge edge = [self trimEdgeAtPoint: p
                               insideClip: clip
                                  inTrack: track
                             outHitOnEdge: &hitEdge];
  if (hitEdge)
    {
      [self selectOnlyClipWithID: clip.uniqueID];
      _dragMode = VEDragModeTrim;
      _trimClipID = [clip.uniqueID retain];
      _trimEdge = edge;
      _trimPreviewTime = edge == VETrimEdgeLeft ? clip.timelineStart
                                                : clip.timelineEnd;
      [self tellTrimming];
      [self invalidateCursorRectsForActiveCursor];
      [[NSCursor resizeLeftRightCursor] set];
      return;
    }

  BOOL alreadySelected = [_selectedClipIDs containsObject: clip.uniqueID];
  if (extend)
    {
      NSMutableArray *updated =
        [NSMutableArray arrayWithArray: _selectedClipIDs];
      if (alreadySelected)
        [updated removeObject: clip.uniqueID];
      else
        [updated addObject: clip.uniqueID];
      self.selectedClipIDs = updated;
      [self notifySelectionChanged];
      return;
    }
  if (!alreadySelected)
    {
      self.selectedClipIDs = @[ clip.uniqueID ];
      [self notifySelectionChanged];
    }

  _dragMode = VEDragModeMayMove;
  _moveAnchorClipID = [clip.uniqueID retain];
  _moveAnchorOriginalStart = clip.timelineStart;
  _moveGrabOffset = [_layout timeForX: p.x] - clip.timelineStart;
}

- (BOOL)isDragging
{
  return _dragMode != VEDragModeNone;
}

- (void)mouseDragged:(NSEvent *)event
{
  NSPoint p = [self convertPoint: event.locationInWindow fromView: nil];
  _dragCurrentPoint = p;

  switch (_dragMode)
    {
      case VEDragModeMayMove:
        if (fabs(p.x - _dragStartPoint.x) > kDragThresholdPixels
            || fabs(p.y - _dragStartPoint.y) > kDragThresholdPixels)
          [self beginMoveDrag];
        break;

      case VEDragModeMove:
        [self updateMoveDrag];
        break;

      case VEDragModeTrim:
        _trimPreviewTime = [self possibleTrimTime:
          [self snappedTime: [_layout timeForX: p.x]
                  excluding: @[ _trimClipID ]]];
        [self setNeedsDisplay: YES];
        [self tellTrimming];
        [[NSCursor resizeLeftRightCursor] set];
        break;

      case VEDragModeRubberBand:
        _rubberBandRect = NSMakeRect(MIN(_dragStartPoint.x, p.x),
                                     MIN(_dragStartPoint.y, p.y),
                                     fabs(p.x - _dragStartPoint.x),
                                     fabs(p.y - _dragStartPoint.y));
        [self setNeedsDisplay: YES];
        break;

      case VEDragModePlayhead:
        {
          double t = [self frameTimeNearest: [_layout timeForX: p.x]];
          self.playheadTime = t;
          [self notifyPlayheadMovedByUser];
        }
        break;

      case VEDragModeMarker:
        /* The marker follows the pointer on screen; the model learns
         * about it on mouse up, so one drag is one undo step. */
        _dragMarkerTime = MAX(0.0, [_layout timeForX: p.x]);
        [self setNeedsDisplay: YES];
        break;

      case VEDragModeTrackResize:
        {
          CGFloat delta = _dragStartPoint.y - p.y;
          CGFloat newHeight = _resizeOriginalHeight + delta;
          newHeight = MAX(_layout.minTrackHeight, MIN(_layout.maxTrackHeight, newHeight));
          _resizeCurrentHeight = newHeight;
          [[NSCursor resizeUpDownCursor] set];
          [self setNeedsDisplay: YES];
        }
        break;

      case VEDragModeNone:
        break;
    }
}

- (void)selectOnlyClipWithID:(NSString *)clipID
{
  if ([_selectedClipIDs isEqualToArray: @[ clipID ]])
    return;
  self.selectedClipIDs = @[ clipID ];
  [self notifySelectionChanged];
}

- (void)mouseUp:(NSEvent *)event
{
  (void) event;
  switch (_dragMode)
    {
      case VEDragModeMove:
        [self finishMoveDrag];
        break;
      case VEDragModeTrim:
        [self finishTrimDrag];
        break;
      case VEDragModeRubberBand:
        [self finishRubberBand];
        break;
      case VEDragModeTrackResize:
        [self finishTrackResize];
        break;
      case VEDragModeMarker:
        [self finishMarkerDrag];
        break;
      case VEDragModeMayMove:
        /* Several clips stay selected on a press, as they may be dragged
         * together; a plain click means the one under the pointer. */
        [self selectOnlyClipWithID: _moveAnchorClipID];
        break;
      case VEDragModePlayhead:
      case VEDragModeNone:
        break;
    }
  [self resetDragState];
  [self setNeedsDisplay: YES];
  [self invalidateCursorRectsForActiveCursor];
}

/* Escape or any explicit cancel backs out of an in-progress drag; the
 * model was never touched during the drag, so dropping state is enough. */
- (void)cancelOperation:(id)sender
{
  (void) sender;
  [self resetDragState];
  [self setNeedsDisplay: YES];
}

- (void)finishTrackResize
{
  if (_resizeCurrentHeight != _resizeOriginalHeight)
    {
      if (_delegate
          && [_delegate respondsToSelector:
                @selector(timelineView:requestResizeTrackWithID:toHeight:)])
        [_delegate timelineView: self
            requestResizeTrackWithID: _resizeTrack.uniqueID
                            toHeight: _resizeCurrentHeight];
    }
}

- (void)resetDragState
{
  BOOL wasTrimming = _dragMode == VEDragModeTrim;
  _dragMode = VEDragModeNone;
  [_moveAnchorClipID release];
  _moveAnchorClipID = nil;
  [_moveOrigins removeAllObjects];
  [_trimClipID release];
  _trimClipID = nil;
  _rubberBandRect = NSZeroRect;
  if (wasTrimming
      && [_delegate respondsToSelector: @selector(timelineViewDidEndTrimming:)])
    [_delegate timelineViewDidEndTrimming: self];
}

- (void)resetCursorRects
{
  [super resetCursorRects];
  [self addCursorRect: self.bounds cursor: [NSCursor arrowCursor]];

  if ([self timeline] == nil)
    return;

  for (VETrack *row in [_layout tracksTopToBottom])
    {
      CGFloat divY = [_layout dividerYForTrack: row];
      NSRect dividerRect = NSMakeRect(NSMinX([self visibleRect]), divY - 2,
                                      _layout.headerWidth, kTrackGap + 4);
      [self addCursorRect: dividerRect cursor: [NSCursor resizeUpDownCursor]];
    }
}

- (void)invalidateCursorRectsForActiveCursor
{
  [self setNeedsDisplay: YES];
}

#pragma mark - Move drag

- (void)beginMoveDrag
{
  if ([_selectedClipIDs count] == 0 || _moveAnchorClipID == nil)
    return;

  _dragMode = VEDragModeMove;
  [_moveOrigins removeAllObjects];

  for (VEClip *clip in [self selectedClips])
    {
      VETrack *track = nil;
      for (VETrack *t in [[self timeline] tracks])
        {
          if ([t.clips containsObject: clip])
            {
              track = t;
              break;
            }
        }
      if (track == nil)
        continue;

      [_moveOrigins addObject:
        @{ @"id": clip.uniqueID,
           @"trackID": track.uniqueID,
           @"start": @(clip.timelineStart),
           @"duration": @(clip.timelineDuration) }];
    }
  [self updateMoveDrag];
}

- (NSDictionary *)moveOriginForID:(NSString *)clipID
{
  for (NSDictionary *origin in _moveOrigins)
    if ([origin[@"id"] isEqualToString: clipID])
      return origin;
  return nil;
}

/* What VEMoveClipCommand moves along with the clip under the pointer: the
 * storyline clips when it stays on the storyline, the others when it stays
 * off it. */
- (BOOL)movesAlong:(NSDictionary *)origin
{
  NSDictionary *anchor = [self moveOriginForID: _moveAnchorClipID];
  if (origin == anchor)
    return YES;
  VETrack *main = [self timeline].mainTrack;
  BOOL fromMain = [anchor[@"trackID"] isEqualToString: main.uniqueID];
  return fromMain == (_moveDestTrack == main)
    && fromMain == [origin[@"trackID"] isEqualToString: main.uniqueID];
}

- (NSArray<NSString *> *)clipIDsMovedAlong
{
  NSMutableArray *ids = [NSMutableArray array];
  for (NSDictionary *origin in _moveOrigins)
    if (![origin[@"id"] isEqualToString: _moveAnchorClipID]
        && [self movesAlong: origin])
      [ids addObject: origin[@"id"]];
  return ids;
}

/* Cuts fall between two pictures, never inside one. */
- (double)frameTimeNearest:(double)time
{
  double fps = _project.settings.fps;
  return fps > 0.0 ? round(time * fps) / fps : time;
}

- (void)updateMoveDrag
{
  NSPoint p = _dragCurrentPoint;
  double raw = [_layout timeForX: p.x] - _moveGrabOffset;
  _moveTargetTime = [self frameTimeNearest:
    [self snappedTime: raw excluding: [self selectedClipIDs]]];

  /* Straying into the ruler keeps the clip on its own track rather than
   * sending it to the top row. */
  if (p.y >= [self rowsTop])
    _moveDestTrack = [_layout trackNearestY: p.y];
  else
    {
      NSDictionary *anchor = [self moveOriginForID: _moveAnchorClipID];
      if (anchor != nil)
        _moveDestTrack = [[self timeline] trackWithID: anchor[@"trackID"]];
    }
  [self setNeedsDisplay: YES];
}

- (void)finishMoveDrag
{
  NSDictionary *anchor = [self moveOriginForID: _moveAnchorClipID];
  if (anchor == nil)
    return;

  if (_moveDestTrack == nil)
    return;
  if (fabs(_moveTargetTime - _moveAnchorOriginalStart) < 1e-9
      && [_moveDestTrack.uniqueID isEqualToString: anchor[@"trackID"]])
    return;                     // a click, not a move

  if (_delegate
      && [_delegate respondsToSelector:
            @selector(timelineView:requestMoveClipWithID:andClipsWithIDs:
                                             toTrackWithID:atTime:)])
    [_delegate timelineView: self
        requestMoveClipWithID: _moveAnchorClipID
              andClipsWithIDs: [self clipIDsMovedAlong]
                toTrackWithID: _moveDestTrack.uniqueID
                       atTime: _moveTargetTime];
}

#pragma mark - Trim drag

/* An edge stops where the media ends and before it meets the other one, and
 * the clip lasts for a whole number of frames. */
- (double)possibleTrimTime:(double)time
{
  VEClip *clip = [[self timeline] clipWithID: _trimClipID];
  double media = [_project assetWithID: clip.assetID].durationSeconds;
  double fps = _project.settings.fps;
  BOOL left = _trimEdge == VETrimEdgeLeft;
  double longest = left
    ? clip.timelineEnd - [clip earliestStartWithMediaLength: media]
    : [clip latestEndWithMediaLength: media] - clip.timelineStart;
  double length = left ? clip.timelineEnd - time : time - clip.timelineStart;
  length = MAX(1.0, round(length * fps)) / fps;
  if (length > longest)
    length = MAX(1.0, floor(longest * fps + 1e-6)) / fps;
  return left ? clip.timelineEnd - length : clip.timelineStart + length;
}

- (void)tellTrimming
{
  if ([_delegate respondsToSelector:
        @selector(timelineView:isTrimmingClipWithID:edge:toTime:)])
    [_delegate timelineView: self
       isTrimmingClipWithID: _trimClipID
                       edge: _trimEdge
                     toTime: _trimPreviewTime];
}

/* The length the clip would have, and what that is more or less than now. */
- (NSString *)trimReadout
{
  VEClip *clip = [[self timeline] clipWithID: _trimClipID];
  double length = _trimEdge == VETrimEdgeLeft
    ? clip.timelineEnd - _trimPreviewTime
    : _trimPreviewTime - clip.timelineStart;
  double change = length - (clip.timelineEnd - clip.timelineStart);
  if (fabs(change) < 0.005)
    change = 0.0;
  return [VENumberText stringWithFormat: _(@"%.2f s (%+.2f s)"), length, change];
}

- (void)finishTrimDrag
{
  if (_trimClipID == nil)
    return;
  if (_delegate
      && [_delegate respondsToSelector:
            @selector(timelineView:requestTrimClipWithID:edge:toTime:)])
    [_delegate timelineView: self
        requestTrimClipWithID: _trimClipID
                         edge: _trimEdge
                        toTime: _trimPreviewTime];
}

#pragma mark - Rubber band

- (void)finishRubberBand
{
  if (NSIsEmptyRect(_rubberBandRect))
    return;

  NSMutableArray *hits = [NSMutableArray array];
  for (VETrack *track in [[self timeline] tracks])
    {
      for (VEClip *clip in track.clips)
        {
          NSRect rect = [_layout clipRectForClip: clip inTrack: track];
          if (NSIntersectsRect(rect, _rubberBandRect))
            [hits addObject: clip.uniqueID];
        }
    }
  if ([hits count] > 0)
    {
      self.selectedClipIDs = hits;
      [self notifySelectionChanged];
    }
}

#pragma mark - Delegate notifications

- (void)notifySelectionChanged
{
  if (_delegate
      && [_delegate respondsToSelector:
            @selector(timelineViewDidChangeSelection:)])
    [_delegate timelineViewDidChangeSelection: self];
}

- (void)notifyPlayheadMovedByUser
{
  if (_delegate
      && [_delegate respondsToSelector:
            @selector(timelineViewDidChangePlayhead:)])
    [_delegate timelineViewDidChangePlayhead: self];
}

#pragma mark - Media dropped here

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender
{
  return [self draggingUpdated: sender];
}

- (NSDragOperation)draggingUpdated:(id <NSDraggingInfo>)sender
{
  if ([[sender draggingPasteboard]
        availableTypeFromArray: [VEMediaDrop pasteboardTypes]] == nil)
    return NSDragOperationNone;

  NSPoint p = [self convertPoint: sender.draggingLocation fromView: nil];
  _dropActive = YES;
  _dropTime = MAX([_layout timeForX: p.x], 0.0);
  _dropTrack = [_layout trackNearestY: p.y];
  /* What is dropped on the storyline goes to a cut, and the marker shows
   * to which. */
  VETimeline *timeline = [self timeline];
  if (_dropTrack == timeline.mainTrack)
    _dropTime = [timeline timeOfStorylineIndex:
      [timeline storylineIndexNearestTime: _dropTime withoutClips: nil]
                                  withoutClips: nil];
  else
    _dropTime = [self snappedTime: _dropTime excluding: @[]];
  [self setNeedsDisplay: YES];
  return NSDragOperationCopy;
}

- (void)draggingExited:(id <NSDraggingInfo>)sender
{
  (void) sender;
  _dropActive = NO;
  [self setNeedsDisplay: YES];
}

- (BOOL)performDragOperation:(id <NSDraggingInfo>)sender
{
  VEMediaDrop *drop =
    [VEMediaDrop dropFromPasteboard: sender.draggingPasteboard];
  if (drop == nil)
    return NO;
  NSArray<VEMediaAsset *> *assets = [drop assetsInProject: _project];
  if ([assets count] > 0)
    {
      if ([_delegate respondsToSelector:
            @selector(timelineView:requestInsertOfAssetsWithIDs:atTime:
                                                        onTrackWithID:)])
        [_delegate timelineView: self
            requestInsertOfAssetsWithIDs: [assets valueForKey: @"uniqueID"]
                                  atTime: _dropTime
                           onTrackWithID: _dropTrack.uniqueID];
    }
  else if ([_delegate respondsToSelector:
             @selector(timelineView:requestInsertOfFiles:atTime:
                                             onTrackWithID:)])
    [_delegate timelineView: self
        requestInsertOfFiles: drop.files
                      atTime: _dropTime
               onTrackWithID: _dropTrack.uniqueID];
  return YES;
}

- (void)concludeDragOperation:(id <NSDraggingInfo>)sender
{
  (void) sender;
  _dropActive = NO;
  [self setNeedsDisplay: YES];
}

#pragma mark - Keyboard

- (void)keyDown:(NSEvent *)event
{
  NSString *characters = [event charactersIgnoringModifiers];
  if ([characters length] == 0)
    {
      [super keyDown: event];
      return;
    }
  unichar key = [characters characterAtIndex: 0];
  NSUInteger mods = event.modifierFlags;
  BOOL shift = (mods & NSShiftKeyMask) != 0;
  BOOL cmd = (mods & NSCommandKeyMask) != 0;
  BOOL alt = (mods & NSAlternateKeyMask) != 0;

  double frame = 1.0 / 30.0;
  if (_project != nil && _project.settings.fps > 0.0)
    frame = 1.0 / _project.settings.fps;

  if (!cmd && (key == NSTabCharacter || key == NSBackTabCharacter))
    {
      [self moveFocusBack: shift || key == NSBackTabCharacter];
      return;
    }
  if (_focusedButton != nil && !cmd)
    {
      if (key == ' ' || key == NSCarriageReturnCharacter)
        {
          [self pressFocusedTrackButton];
          return;
        }
      [self focusTrackButton: nil];
      if (key == '\e')
        return;
    }

  if (cmd)
    {
      switch (key)
        {
          case 'z':
          case 'Z':
            if (shift)
              [self forwardSelector: @selector(timelineViewDidRequestRedo:)];
            else
              [self forwardSelector: @selector(timelineViewDidRequestUndo:)];
            return;
          case 'x':
          case 'X':
            [self forwardSelector: @selector(timelineViewDidRequestCutSelected:)];
            return;
          case 'c':
          case 'C':
            [self forwardSelector: @selector(timelineViewDidRequestCopySelected:)];
            return;
          case 'v':
          case 'V':
            [self forwardSelector: @selector(timelineViewDidRequestPaste:)];
            return;
          case 'a':
          case 'A':
            [self forwardSelector: @selector(timelineViewDidRequestSelectAll:)];
            return;
          case '0':
          case ')':
            [self forwardSelector: @selector(timelineViewDidRequestZoomToFit:)];
            return;
          case '+':
          case '=':
            [self zoomIn];
            return;
          case ']':
            [self gotoNextEditPoint];
            return;
          case '[':
            [self gotoPreviousEditPoint];
            return;
          case '-':
          case '_':
            [self zoomOut];
            return;
          case '\t':
            if (shift)
              [[self window] makeFirstResponder: [[self window] initialFirstResponder]];
            else
              [[self window] makeFirstResponder: nil];
            return;
          default:
            break;
        }
    }
  else
    {
      switch (key)
        {
          case ' ':
            [self forwardSelector: @selector(timelineViewDidRequestTogglePlayback:)];
            return;
          case 'j':
          case 'J':
          case 'k':
          case 'K':
          case 'l':
          case 'L':
            if ([_delegate respondsToSelector:
                  @selector(timelineView:requestShuttle:)])
              [_delegate timelineView: self
                       requestShuttle: VEShuttleDirectionOfKey(key)];
            return;
          case 's':
          case 'S':
            [self forwardSelector: @selector(timelineViewDidRequestSplitAtPlayhead:)];
            return;
          case 'd':
          case 'D':
            [self forwardSelector: @selector(timelineViewDidRequestDuplicateSelected:)];
            return;
          case 'm':
          case 'M':
            if ([_delegate respondsToSelector:
                  @selector(timelineView:requestAddMarkerAtTime:)])
              [_delegate timelineView: self
               requestAddMarkerAtTime: _playheadTime];
            return;
          case 'i':
          case 'I':
            [self forwardSelector: @selector(timelineViewDidRequestMarkIn:)];
            return;
          case 'o':
          case 'O':
            [self forwardSelector: @selector(timelineViewDidRequestMarkOut:)];
            return;
          case 'n':
          case 'N':
          case 't':
          case 'T':
            /* Through the setter so key-value observers (Snap toolbar
               icon, menu checkmark) follow the keyboard too. */
            self.snappingEnabled = !_snappingEnabled;
            if (_delegate
                && [_delegate respondsToSelector:
                      @selector(timelineViewDidChangeSnapping:)])
              [_delegate timelineViewDidChangeSnapping: self];
            return;
          case 0x7F:
          case 0xF728:
            [self forwardSelector: @selector(timelineViewDidRequestDeleteSelected:)];
            return;
          /* Like in other editors: the arrows walk the playhead, alt
           * walks the selection from clip to clip instead. */
          case NSLeftArrowFunctionKey:
            if (alt)
              [self selectPreviousClip];
            else
              {
                self.playheadTime =
                  MAX(0.0, _playheadTime - (shift ? 1.0 : frame));
                [self notifyPlayheadMovedByUser];
              }
            return;
          case NSRightArrowFunctionKey:
            if (alt)
              [self selectNextClip];
            else
              {
                self.playheadTime = _playheadTime + (shift ? 1.0 : frame);
                [self notifyPlayheadMovedByUser];
              }
            return;
          case NSDownArrowFunctionKey:
            if (alt)
              [self selectClipOnNextTrack];
            else
              [self forwardSelector:
                      @selector(timelineViewDidRequestNextEdit:)];
            return;
          case NSUpArrowFunctionKey:
            if (alt)
              [self selectClipOnPreviousTrack];
            else
              [self forwardSelector:
                      @selector(timelineViewDidRequestPreviousEdit:)];
            return;
          case 0xF729:
            self.playheadTime = 0.0;
            [self notifyPlayheadMovedByUser];
            return;
          case 0xF72B:
            self.playheadTime = [self displayedDuration];
            [self notifyPlayheadMovedByUser];
            return;
          case '+':
          case '=':
            [self zoomIn];
            return;
          case '-':
            [self zoomOut];
            return;
          case '\r':
          case '\n':
            [self enterClipForTrimming];
            return;
          /* Cutting at the playhead and nudging, the keys other editors
           * use, so a clip can be shortened and placed without a mouse. */
          case '[':
            [self forwardSelector:
                    @selector(timelineViewDidRequestTrimStartToPlayhead:)];
            return;
          case ']':
            [self forwardSelector:
                    @selector(timelineViewDidRequestTrimEndToPlayhead:)];
            return;
          case '1': case '2': case '3': case '4': case '5':
          case '6': case '7': case '8': case '9':
            if ([_delegate respondsToSelector:
                  @selector(timelineView:requestCutToAngle:)])
              [_delegate timelineView: self
                    requestCutToAngle: key - '0'];
            return;
          case ',':
          case '.':
            if ([_delegate respondsToSelector:
                  @selector(timelineView:requestNudgeByFrames:)])
              [_delegate timelineView: self
                 requestNudgeByFrames: key == ',' ? -1 : 1];
            return;
          case '\e':
            [self cancelOperation: self];
            return;
          default:
            break;
        }
    }
  [super keyDown: event];
}

- (void)selectNextClip
{
  VETimeline *tl = [self timeline];
  if (tl == nil)
    return;

  NSArray<VEClip *> *allClips = [tl allClips];
  if ([allClips count] == 0)
    return;

  NSString *currentID = _selectedClipIDs.firstObject;
  VEClip *current = nil;
  NSInteger currentIndex = -1;

  if (currentID != nil)
    {
      for (NSInteger i = 0; i < (NSInteger)[allClips count]; i++)
        {
          if ([allClips[i].uniqueID isEqualToString: currentID])
            {
              current = allClips[i];
              currentIndex = i;
              break;
            }
        }
    }

  if (current == nil)
    {
      self.selectedClipIDs = @[ allClips[0].uniqueID ];
      [self notifySelectionChanged];
      [self scrollToTime: allClips[0].timelineStart];
      return;
    }

  NSInteger nextIndex = currentIndex + 1;
  if (nextIndex >= (NSInteger)[allClips count])
    return;

  VEClip *next = allClips[nextIndex];
  self.selectedClipIDs = @[ next.uniqueID ];
  [self notifySelectionChanged];
  [self scrollToTime: next.timelineStart];
}

- (void)selectPreviousClip
{
  VETimeline *tl = [self timeline];
  if (tl == nil)
    return;

  NSArray<VEClip *> *allClips = [tl allClips];
  if ([allClips count] == 0)
    return;

  NSString *currentID = _selectedClipIDs.firstObject;
  VEClip *current = nil;
  NSInteger currentIndex = -1;

  if (currentID != nil)
    {
      for (NSInteger i = 0; i < (NSInteger)[allClips count]; i++)
        {
          if ([allClips[i].uniqueID isEqualToString: currentID])
            {
              current = allClips[i];
              currentIndex = i;
              break;
            }
        }
    }

  if (current == nil)
    {
      self.selectedClipIDs = @[ allClips.lastObject.uniqueID ];
      [self notifySelectionChanged];
      [self scrollToTime: allClips.lastObject.timelineStart];
      return;
    }

  NSInteger prevIndex = currentIndex - 1;
  if (prevIndex < 0)
    return;

  VEClip *prev = allClips[prevIndex];
  self.selectedClipIDs = @[ prev.uniqueID ];
  [self notifySelectionChanged];
  [self scrollToTime: prev.timelineStart];
}

- (void)selectClipOnNextTrack
{
  VETimeline *tl = [self timeline];
  if (tl == nil)
    return;

  VEClip *current = [self firstSelectedClip];
  if (current == nil)
    {
      NSArray<VEClip *> *allClips = [tl allClips];
      if ([allClips count] > 0)
        {
          self.selectedClipIDs = @[ allClips[0].uniqueID ];
          [self notifySelectionChanged];
        }
      return;
    }

  VETrack *currentTrack = nil;
  for (VETrack *track in tl.tracks)
    {
      if ([[track clips] containsObject: current])
        {
          currentTrack = track;
          break;
        }
    }

  if (currentTrack == nil)
    return;

  NSArray<VETrack *> *tracks = [tl tracksInDisplayOrder];
  NSInteger currentTrackIndex = [tracks indexOfObject: currentTrack];
  if (currentTrackIndex == NSNotFound || currentTrackIndex >= (NSInteger)[tracks count] - 1)
    return;

  VETrack *nextTrack = tracks[currentTrackIndex + 1];
  if ([nextTrack.clips count] == 0)
    return;

  VEClip *closest = nil;
  double closestDist = DBL_MAX;
  for (VEClip *clip in nextTrack.clips)
    {
      double dist = fabs(clip.timelineStart - current.timelineStart);
      if (dist < closestDist)
        {
          closestDist = dist;
          closest = clip;
        }
    }

  if (closest != nil)
    {
      self.selectedClipIDs = @[ closest.uniqueID ];
      [self notifySelectionChanged];
      [self scrollToTime: closest.timelineStart];
    }
}

- (void)selectClipOnPreviousTrack
{
  VETimeline *tl = [self timeline];
  if (tl == nil)
    return;

  VEClip *current = [self firstSelectedClip];
  if (current == nil)
    {
      NSArray<VEClip *> *allClips = [tl allClips];
      if ([allClips count] > 0)
        {
          self.selectedClipIDs = @[ allClips.lastObject.uniqueID ];
          [self notifySelectionChanged];
        }
      return;
    }

  VETrack *currentTrack = nil;
  for (VETrack *track in tl.tracks)
    {
      if ([[track clips] containsObject: current])
        {
          currentTrack = track;
          break;
        }
    }

  if (currentTrack == nil)
    return;

  NSArray<VETrack *> *tracks = [tl tracksInDisplayOrder];
  NSInteger currentTrackIndex = [tracks indexOfObject: currentTrack];
  if (currentTrackIndex == 0)
    return;

  VETrack *prevTrack = tracks[currentTrackIndex - 1];
  if ([prevTrack.clips count] == 0)
    return;

  VEClip *closest = nil;
  double closestDist = DBL_MAX;
  for (VEClip *clip in prevTrack.clips)
    {
      double dist = fabs(clip.timelineStart - current.timelineStart);
      if (dist < closestDist)
        {
          closestDist = dist;
          closest = clip;
        }
    }

  if (closest != nil)
    {
      self.selectedClipIDs = @[ closest.uniqueID ];
      [self notifySelectionChanged];
      [self scrollToTime: closest.timelineStart];
    }
}

- (void)enterClipForTrimming
{
  VEClip *clip = [self firstSelectedClip];
  if (clip == nil)
    return;

  [[self window] makeFirstResponder: self];
}

- (void)forwardSelector:(SEL)action
{
  if (_delegate && [_delegate respondsToSelector: action])
    {
      NSInvocation *invocation = [NSInvocation
        invocationWithMethodSignature:
          [(id)_delegate methodSignatureForSelector: action]];
      [invocation setSelector: action];
      [invocation setTarget: _delegate];
      [invocation setArgument: &self atIndex: 2];
      [invocation invoke];
    }
}

#pragma mark - Context menu

/* The ruler carries the markers, so its menu is about them. */
- (NSMenu *)rulerMenuAtPoint:(NSPoint)p
{
  _rulerMenuTime = MAX(0.0, [_layout timeForX: p.x]);
  NSString *markerID = [self markerIDAtPoint: p];
  self.selectedMarkerID = markerID;

  NSMenu *menu = [[NSMenu alloc] init];
  if (markerID != nil)
    {
      [menu addItemWithTitle: _(@"Rename Marker...")
                      action: @selector(renameMarkerAction:)
               keyEquivalent: @""];
      [menu addItemWithTitle: _(@"Delete Marker")
                      action: @selector(deleteMarkerAction:)
               keyEquivalent: @""];
    }
  else
    {
      [menu addItemWithTitle: _(@"Add Marker Here")
                      action: @selector(addMarkerHereAction:)
               keyEquivalent: @""];
    }
  for (NSMenuItem *item in [menu itemArray])
    [item setTarget: self];
  if ([[self markedRange] containsTime: _rulerMenuTime])
    {
      [menu addItem: [NSMenuItem separatorItem]];
      [menu addItemWithTitle: _(@"Ripple Delete Range")
                      action: @selector(rippleDeleteRange:)
               keyEquivalent: @""];
      [menu addItemWithTitle: _(@"Lift Range")
                      action: @selector(liftRange:)
               keyEquivalent: @""];
      [menu addItemWithTitle: _(@"Clear In and Out")
                      action: @selector(clearInAndOut:)
               keyEquivalent: @""];
    }
  return [menu autorelease];
}

- (void)addMarkerHereAction:(id)sender
{
  (void) sender;
  if ([_delegate respondsToSelector:
        @selector(timelineView:requestAddMarkerAtTime:)])
    [_delegate timelineView: self requestAddMarkerAtTime: _rulerMenuTime];
}

- (void)renameMarkerAction:(id)sender
{
  (void) sender;
  if (_selectedMarkerID != nil
      && [_delegate respondsToSelector:
            @selector(timelineView:requestRenameMarkerWithID:)])
    [_delegate timelineView: self
     requestRenameMarkerWithID: _selectedMarkerID];
}

- (void)deleteMarkerAction:(id)sender
{
  (void) sender;
  if (_selectedMarkerID != nil
      && [_delegate respondsToSelector:
            @selector(timelineView:requestRemoveMarkerWithID:)])
    [_delegate timelineView: self
     requestRemoveMarkerWithID: _selectedMarkerID];
}

/* A clip's menu is the short form of the Clip menu and comes from the
 * delegate. Beside the clips it is about the place and its track. */
- (NSMenu *)menuForEvent:(NSEvent *)event
{
  NSPoint p = [self convertPoint: event.locationInWindow fromView: nil];
  if (p.y < NSMaxY([self rulerRect]))
    return [self rulerMenuAtPoint: p];
  if (NSPointInRect(p, [self subtitleRow]))
    return [self subtitleMenuAtPoint: p];
  VETrack *rowTrack = nil;
  VEClip *clip = [self clipAtPoint: p outTrack: &rowTrack];
  if (rowTrack != nil)
    self.currentTrack = rowTrack;
  if (clip != nil && ![self isPointInHeaderColumn: p])
    {
      [self selectClipForMenu: clip];
      return [_delegate respondsToSelector:
                @selector(menuForClipsInTimelineView:)]
        ? [_delegate menuForClipsInTimelineView: self] : nil;
    }
  if (rowTrack == nil)
    return nil;

  return [_delegate respondsToSelector: @selector(menuForTrackInTimelineView:)]
    ? [_delegate menuForTrackInTimelineView: self] : nil;
}

- (NSMenu *)subtitleMenuAtPoint:(NSPoint)p
{
  VESubtitle *subtitle = [self subtitleAtPoint: p];
  if (subtitle == nil || p.x < NSMinX([self visibleRect]) + [self headerWidth])
    return nil;
  [self selectSubtitle: subtitle opens: NO];
  NSMenu *menu = [[[NSMenu alloc] init] autorelease];
  [[menu addItemWithTitle: _(@"Edit Subtitle...")
                   action: @selector(editSubtitleAction:)
            keyEquivalent: @""] setTarget: self];
  [[menu addItemWithTitle: _(@"Remove Subtitle")
                   action: @selector(removeSubtitleAction:)
            keyEquivalent: @""] setTarget: self];
  return menu;
}

- (void)editSubtitleAction:(id)sender
{
  (void)sender;
  [self selectSubtitle: [self selectedSubtitle] opens: YES];
}

- (void)removeSubtitleAction:(id)sender
{
  (void)sender;
  [self forwardSelector: @selector(timelineViewDidRequestDeleteSelected:)];
}

/* A menu opened on one of several selected clips is about all of them. */
- (void)selectClipForMenu:(VEClip *)clip
{
  if ([_selectedClipIDs containsObject: clip.uniqueID])
    return;
  self.selectedClipIDs = @[ clip.uniqueID ];
  [self notifySelectionChanged];
}

#pragma mark - Drawing

- (void)drawRect:(NSRect)dirtyRect
{
  [self drawTrackBackgrounds];
  if (_gridInterval > 0.0)
    [self drawGridLines];
  [self drawClipsInRect: dirtyRect];
  [self drawTransitionsInRect: dirtyRect];
  [self drawTrackDividers];
  [self drawRulerArea];
  [self drawInAndOutPoints];
  [self drawSubtitlesInRect: dirtyRect];
  [self drawMarkedRange];
  [self drawMarkers];
  [self drawPlayhead];
  [self drawDragOverlays];
  if (_dropActive)
    [self drawDropIndicator];
  [self drawTrackHeaders];
  if (_dragMode == VEDragModeRubberBand)
    [self drawRubberBand];
}

- (void)drawTrackBackgrounds
{
  for (VETrack *track in [_layout tracksTopToBottom])
    {
      NSRect row = NSMakeRect(0, [_layout yForTrack: track],
                              self.bounds.size.width, track.effectiveHeight);
      [VETrackColor(track.kind) setFill];
      NSRectFill(row);
    }
}

- (void)drawTrackDividers
{
  for (VETrack *track in [_layout tracksTopToBottom])
    {
      CGFloat divY = [_layout dividerYForTrack: track];

      BOOL isResizing = (_dragMode == VEDragModeTrackResize && _resizeTrack == track);
      if (isResizing)
        {
          [[NSColor colorWithCalibratedRed: 0.3 green: 0.5 blue: 0.9 alpha: 0.4] setFill];
          NSRectFill(NSMakeRect(0, divY - 2, self.bounds.size.width, kTrackGap + 4));
        }

      [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.15] setStroke];
      NSBezierPath *path = [NSBezierPath bezierPath];
      [path moveToPoint: NSMakePoint(_layout.headerWidth, divY)];
      [path lineToPoint: NSMakePoint(self.bounds.size.width, divY)];
      [path setLineWidth: 1.0];
      [path stroke];
    }
}

/* Rows of one kind share a colour, so the header is what tells V2 from
 * V3. It also carries the buttons of the track and stays at the
 * left edge of the visible area while the film scrolls past it. */
- (void)drawTrackHeaders
{
  VETimeline *timeline = [self timeline];
  if (timeline == nil)
    return;

  NSFont *font = [NSFont boldSystemFontOfSize: 10];
  NSDictionary *nameAttributes = @{
    NSFontAttributeName: font,
    NSForegroundColorAttributeName:
      [NSColor colorWithCalibratedWhite: 0.15 alpha: 1.0]
  };
  /* The current track is what Timeline > Remove Track acts on, so its
   * header stands out. */
  NSDictionary *currentAttributes = @{
    NSFontAttributeName: font,
    NSForegroundColorAttributeName: [NSColor whiteColor]
  };

  CGFloat left = NSMinX([self visibleRect]);

  for (VETrack *track in [_layout tracksTopToBottom])
    {
      BOOL current = (track == _currentTrack);
      NSRect header = [self headerRectForTrack: track];

      [(current
        ? [NSColor colorWithCalibratedRed: 0.24 green: 0.42 blue: 0.76
                                    alpha: 1.0]
        : [NSColor colorWithCalibratedWhite: 0.88 alpha: 1.0]) setFill];
      NSRectFill(header);

      [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.2] setStroke];
      NSBezierPath *edge = [NSBezierPath bezierPath];
      [edge moveToPoint: NSMakePoint(NSMaxX(header), NSMinY(header))];
      [edge lineToPoint: NSMakePoint(NSMaxX(header), NSMaxY(header))];
      [edge moveToPoint: NSMakePoint(NSMinX(header), NSMaxY(header))];
      [edge lineToPoint: NSMakePoint(NSMaxX(header), NSMaxY(header))];
      [edge setLineWidth: 1.0];
      [edge stroke];

      NSString *name = [timeline nameForTrack: track];
      [name drawAtPoint: NSMakePoint(NSMinX(header) + 8, NSMinY(header) + 5)
         withAttributes: current ? currentAttributes : nameAttributes];

      for (NSNumber *button in [self buttonsOfTrack: track])
        [self drawButton: [button integerValue] ofTrack: track];
    }
  if (_focusedButton != nil)
    {
      VETrack *track = [timeline trackWithID: _focusedButton[0]];
      NSRect button = [self rectOfButton: [_focusedButton[1] integerValue]
                                forTrack: track];
      NSBezierPath *ring = [NSBezierPath
        bezierPathWithRoundedRect: NSInsetRect(button, -2.0, -2.0)
                          xRadius: 5
                          yRadius: 5];
      [[NSColor keyboardFocusIndicatorColor] setStroke];
      [ring setLineWidth: 2.0];
      [ring stroke];
    }

  /* The strip beside the ruler belongs to the headers too, so that no
   * tick label slides out from under them. */
  NSRect corner = [self rulerRect];
  corner.origin.x = left;
  corner.size.width = _layout.headerWidth;
  [[NSColor colorWithCalibratedWhite: 0.88 alpha: 1.0] setFill];
  NSRectFill(corner);
  [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.2] setFill];
  NSRectFillUsingOperation(NSMakeRect(left, NSMaxY(corner) - 1.0,
                                      NSWidth(corner), 1.0),
                           NSCompositeSourceOver);
  [self drawSubtitleHeader];
}

- (void)drawButton:(VETrackButton)button ofTrack:(VETrack *)track
{
  NSRect rect = [self rectOfButton: button forTrack: track];
  switch (button)
    {
      case VETrackButtonMute:
        [self drawTrackButton: rect title: @"M" on: track.muted
                      onColor: [NSColor colorWithCalibratedRed: 0.85
                                                         green: 0.25
                                                          blue: 0.2
                                                         alpha: 1.0]];
        break;
      case VETrackButtonSolo:
        [self drawTrackButton: rect title: @"S" on: track.soloed
                      onColor: [NSColor colorWithCalibratedRed: 0.95
                                                         green: 0.7
                                                          blue: 0.15
                                                         alpha: 1.0]];
        break;
      case VETrackButtonHide:
        [self drawTrackButton: rect title: @"" on: track.hidden
                      onColor: [NSColor colorWithCalibratedRed: 0.85
                                                         green: 0.25
                                                          blue: 0.2
                                                         alpha: 1.0]];
        [self drawEyeInRect: rect closed: track.hidden];
        break;
    }
}

/* An open eye while the track is seen, a crossed one while it is hidden. */
- (void)drawEyeInRect:(NSRect)rect closed:(BOOL)closed
{
  NSPoint middle = NSMakePoint(NSMidX(rect), NSMidY(rect));
  NSBezierPath *eye = [NSBezierPath bezierPath];
  [eye moveToPoint: NSMakePoint(middle.x - 6.0, middle.y)];
  [eye curveToPoint: NSMakePoint(middle.x + 6.0, middle.y)
      controlPoint1: NSMakePoint(middle.x - 3.0, middle.y - 5.0)
      controlPoint2: NSMakePoint(middle.x + 3.0, middle.y - 5.0)];
  [eye curveToPoint: NSMakePoint(middle.x - 6.0, middle.y)
      controlPoint1: NSMakePoint(middle.x + 3.0, middle.y + 5.0)
      controlPoint2: NSMakePoint(middle.x - 3.0, middle.y + 5.0)];
  [(closed ? [NSColor whiteColor]
           : [NSColor colorWithCalibratedWhite: 0.3 alpha: 1.0]) set];
  [eye setLineWidth: 1.2];
  [eye stroke];
  [[NSBezierPath bezierPathWithOvalInRect:
    NSMakeRect(middle.x - 1.8, middle.y - 1.8, 3.6, 3.6)] fill];
  if (closed)
    {
      NSBezierPath *stroke = [NSBezierPath bezierPath];
      [stroke moveToPoint: NSMakePoint(middle.x - 5.0, middle.y + 5.0)];
      [stroke lineToPoint: NSMakePoint(middle.x + 5.0, middle.y - 5.0)];
      [stroke setLineWidth: 1.5];
      [stroke stroke];
    }
}

- (void)drawTrackButton:(NSRect)rect
                  title:(NSString *)title
                     on:(BOOL)on
                onColor:(NSColor *)onColor
{
  [(on ? onColor : [NSColor colorWithCalibratedWhite: 0.97 alpha: 1.0])
    setFill];
  NSBezierPath *path =
    [NSBezierPath bezierPathWithRoundedRect: rect xRadius: 3 yRadius: 3];
  [path fill];
  [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.3] setStroke];
  [path setLineWidth: 1.0];
  [path stroke];

  NSDictionary *attributes = @{
    NSFontAttributeName: [NSFont boldSystemFontOfSize: 9],
    NSForegroundColorAttributeName:
      on ? [NSColor whiteColor]
         : [NSColor colorWithCalibratedWhite: 0.3 alpha: 1.0]
  };
  NSSize size = [title sizeWithAttributes: attributes];
  [title drawAtPoint: NSMakePoint(NSMidX(rect) - size.width / 2.0,
                                  NSMidY(rect) - size.height / 2.0)
      withAttributes: attributes];
}

- (void)drawGridLines
{
  if (_gridInterval <= 0.0)
    return;
  CGFloat height = [_layout contentHeight];
  [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.2] setStroke];
  NSBezierPath *path = [NSBezierPath bezierPath];
  [path setLineWidth: 0.5];

  double visibleStart = [_layout timeForX: NSMinX([self visibleRect]) - 60.0];
  double visibleEnd = [_layout timeForX: NSMaxX([self visibleRect])];

  double startGrid = floor(visibleStart / _gridInterval) * _gridInterval;
  for (double t = startGrid; t <= visibleEnd + _gridInterval; t += _gridInterval)
    {
      CGFloat x = [_layout xForTime: t];
      [path moveToPoint: NSMakePoint(x, 0)];
      [path lineToPoint: NSMakePoint(x, height)];
    }
  [path stroke];
}

- (void)drawClipsInRect:(NSRect)dirtyRect
{
  VETimeline *timeline = [self timeline];
  if (timeline == nil)
    return;
  for (VETrack *track in [_layout tracksTopToBottom])
    {
      for (VEClip *clip in track.clips)
        {
          NSRect rect = [_layout clipRectForClip: clip inTrack: track];
          if (!NSIntersectsRect(rect, dirtyRect))
            continue;
          [self drawClip: clip rect: rect kind: track.kind];
          if (track.mediaType == VETrackMediaTypeVideo ? track.hidden
                                                       : track.muted)
            {
              /* Nothing of it reaches the film. */
              [[NSColor colorWithCalibratedWhite: 0.93 alpha: 0.6] set];
              NSRectFillUsingOperation(rect, NSCompositeSourceOver);
            }
        }
    }
}

- (NSImage *)thumbnailForAssetID:(NSString *)assetID
{
  if (assetID == nil)
    return nil;
  NSImage *cached = _thumbnailCache[assetID];
  if (cached != nil)
    return cached;

  VEMediaAsset *asset = [_project assetWithID: assetID];
  if (asset.thumbnailPath == nil)
    return nil;
  NSImage *image = [[NSImage alloc] initWithContentsOfFile:
                                             asset.thumbnailPath];
  if (image == nil)
    return nil;
  _thumbnailCache[assetID] = image;
  [image release];
  return image;
}

/* "2x", with an arrow in front when the clip plays backwards; nil for a clip
 * that plays as it was filmed. */
- (NSString *)speedBadgeForClip:(VEClip *)clip
{
  BOOL fast = fabs(clip.speed - 1.0) > 1e-6;
  if (clip.isTitleClip || clip.isFrozen || (!fast && !clip.isReversed))
    return nil;
  NSString *speed = [VENumberText stringWithFormat: @"%.3gx", clip.speed];
  return clip.isReversed
    ? [NSString stringWithFormat: @"%C %@", (unichar)0x25C0, speed] : speed;
}

- (NSDictionary *)speedBadgeAttributes
{
  return @{ NSFontAttributeName: [self clipLabelFont],
            NSForegroundColorAttributeName: [NSColor blackColor] };
}

- (NSRect)speedBadgeRectForClip:(VEClip *)clip inClipRect:(NSRect)rect
{
  NSString *badge = [self speedBadgeForClip: clip];
  if (badge == nil)
    return NSZeroRect;
  NSSize size = [badge sizeWithAttributes: [self speedBadgeAttributes]];
  CGFloat width = ceil(size.width) + 10;
  /* Beside the trim handle, so that the end can still be dragged. */
  CGFloat right = NSMaxX(rect) - _layout.trimHandleWidth - 1;
  if (right - width < NSMinX(rect) + _layout.trimHandleWidth)
    return NSZeroRect;
  return NSMakeRect(floor(right - width), floor(NSMinY(rect)) + 3,
                    width, ceil(size.height) + 2);
}

- (NSRect)speedBadgeRectForClip:(VEClip *)clip inTrack:(VETrack *)track
{
  return [self speedBadgeRectForClip: clip
                          inClipRect: [_layout clipRectForClip: clip
                                                       inTrack: track]];
}

- (void)drawSpeedBadgeForClip:(VEClip *)clip inClipRect:(NSRect)rect
{
  NSRect badgeRect = [self speedBadgeRectForClip: clip inClipRect: rect];
  if (NSIsEmptyRect(badgeRect))
    return;
  CGFloat radius = NSHeight(badgeRect) / 2;
  NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect: badgeRect
                                                       xRadius: radius
                                                       yRadius: radius];
  [[NSColor colorWithCalibratedRed: 1.0 green: 0.85 blue: 0.3 alpha: 1.0]
    setFill];
  [pill fill];
  [[self speedBadgeForClip: clip]
       drawAtPoint: NSMakePoint(NSMinX(badgeRect) + 5, NSMinY(badgeRect) + 1)
    withAttributes: [self speedBadgeAttributes]];
}

- (NSRect)voiceBadgeRectForClip:(VEClip *)clip inClipRect:(NSRect)rect
{
  if (!clip.enhancesVoice)
    return NSZeroRect;
  NSRect speed = [self speedBadgeRectForClip: clip inClipRect: rect];
  CGFloat right = NSIsEmptyRect(speed)
    ? NSMaxX(rect) - _layout.trimHandleWidth - 1 : NSMinX(speed) - 3;
  CGFloat height = ceil([@"x" sizeWithAttributes:
    [self speedBadgeAttributes]].height) + 2;
  CGFloat width = height + 2;
  if (right - width < NSMinX(rect) + _layout.trimHandleWidth)
    return NSZeroRect;
  return NSMakeRect(floor(right - width), floor(NSMinY(rect)) + 3,
                    width, height);
}

- (NSRect)voiceBadgeRectForClip:(VEClip *)clip inTrack:(VETrack *)track
{
  return [self voiceBadgeRectForClip: clip
                          inClipRect: [_layout clipRectForClip: clip
                                                       inTrack: track]];
}

- (void)drawVoiceBadgeForClip:(VEClip *)clip inClipRect:(NSRect)rect
{
  NSRect badge = [self voiceBadgeRectForClip: clip inClipRect: rect];
  if (NSIsEmptyRect(badge))
    return;
  CGFloat radius = NSHeight(badge) / 2;
  [[NSColor colorWithCalibratedRed: 1.0 green: 0.85 blue: 0.3 alpha: 1.0]
    setFill];
  [[NSBezierPath bezierPathWithRoundedRect: badge xRadius: radius
                                   yRadius: radius] fill];

  /* A microphone in its holder; the view counts from the top. */
  CGFloat unit = NSHeight(badge) / 14.0;
  CGFloat x = NSMidX(badge);
  CGFloat y = NSMinY(badge);
  [[NSColor blackColor] set];
  [[NSBezierPath bezierPathWithRoundedRect:
      NSMakeRect(x - 1.7 * unit, y + 2.0 * unit, 3.4 * unit, 6.0 * unit)
                                   xRadius: 1.7 * unit
                                   yRadius: 1.7 * unit] fill];
  NSBezierPath *holder = [NSBezierPath bezierPath];
  [holder setLineWidth: unit];
  [holder moveToPoint: NSMakePoint(x - 3.2 * unit, y + 5.5 * unit)];
  [holder curveToPoint: NSMakePoint(x + 3.2 * unit, y + 5.5 * unit)
         controlPoint1: NSMakePoint(x - 3.2 * unit, y + 11.0 * unit)
         controlPoint2: NSMakePoint(x + 3.2 * unit, y + 11.0 * unit)];
  [holder moveToPoint: NSMakePoint(x, y + 9.6 * unit)];
  [holder lineToPoint: NSMakePoint(x, y + 11.8 * unit)];
  [holder moveToPoint: NSMakePoint(x - 2.2 * unit, y + 11.8 * unit)];
  [holder lineToPoint: NSMakePoint(x + 2.2 * unit, y + 11.8 * unit)];
  [holder stroke];
}

- (NSString *)labelOfClip:(VEClip *)clip
{
  NSString *missing = _missingFiles[clip.uniqueID];
  if (missing != nil)
    return [NSString stringWithFormat: @"%@: %@", _(@"Media not found"),
                     [missing lastPathComponent]];
  if (!clip.isTitleClip)
    {
      NSString *name = [_project assetWithID: clip.assetID].name ?: @"?";
      return clip.isFrozen
        ? [NSString stringWithFormat: @"%@: %@", _(@"Freeze Frame"), name]
        : name;
    }

  NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  NSString *text = [clip.titlePayload[VETitleTextKey] ?: @""
    stringByTrimmingCharactersInSet: space];
  NSRange end = [text rangeOfCharacterFromSet:
    [NSCharacterSet newlineCharacterSet]];
  if (end.length > 0)
    text = [[[text substringToIndex: end.location]
      stringByTrimmingCharactersInSet: space]
      stringByAppendingString: @"\u2026"];
  if ([clip isGap])
    return _(@"Gap");
  return [@"T: " stringByAppendingString: text];
}

/* Red and black like a barrier, for a clip that shows only a placeholder. */
- (void)drawStripesInRect:(NSRect)rect
{
  const CGFloat step = 16.0;
  CGFloat height = NSHeight(rect);
  /* A long clip has more stripes than anybody can see. */
  NSRect seen = NSIntersectionRect(rect, [self visibleRect]);
  if (NSIsEmptyRect(seen))
    return;
  [NSGraphicsContext saveGraphicsState];
  [[NSBezierPath bezierPathWithRoundedRect: rect xRadius: 4 yRadius: 4]
    addClip];
  [[NSColor colorWithCalibratedRed: 0.75 green: 0.1 blue: 0.1 alpha: 1.0]
    setFill];
  NSRectFill(seen);
  NSBezierPath *stripes = [NSBezierPath bezierPath];
  CGFloat x = NSMinX(rect)
    + floor((NSMinX(seen) - height - NSMinX(rect)) / step) * step;
  for (; x < NSMaxX(seen); x += step)
    {
      [stripes moveToPoint: NSMakePoint(x, NSMaxY(rect))];
      [stripes lineToPoint: NSMakePoint(x + height, NSMinY(rect))];
      [stripes lineToPoint: NSMakePoint(x + height + step / 2.0, NSMinY(rect))];
      [stripes lineToPoint: NSMakePoint(x + step / 2.0, NSMaxY(rect))];
      [stripes closePath];
    }
  [[NSColor colorWithCalibratedWhite: 0.1 alpha: 1.0] setFill];
  [stripes fill];
  [NSGraphicsContext restoreGraphicsState];
}

/* A diamond along the lower edge for each time at which the clip has a
 * keyframe. */
- (void)drawKeyframesOfClip:(VEClip *)clip inRect:(NSRect)inner
{
  static const CGFloat kHalf = 3.5;
  double length = [clip timelineDuration];
  CGFloat y = NSMaxY(inner) - kHalf - 3.0;
  for (NSNumber *time in [clip keyframeTimes])
    {
      double at = [time doubleValue];
      if (at < 0.0 || at > length + 1.0e-6)
        {
          continue;
        }
      CGFloat x = NSMinX(inner) + at / length * NSWidth(inner);
      x = MAX(NSMinX(inner) + kHalf + 1.0, MIN(NSMaxX(inner) - kHalf - 1.0, x));
      NSBezierPath *diamond = [NSBezierPath bezierPath];
      [diamond moveToPoint: NSMakePoint(x - kHalf, y)];
      [diamond lineToPoint: NSMakePoint(x, y - kHalf)];
      [diamond lineToPoint: NSMakePoint(x + kHalf, y)];
      [diamond lineToPoint: NSMakePoint(x, y + kHalf)];
      [diamond closePath];
      [[NSColor whiteColor] setFill];
      [diamond fill];
      [[NSColor blackColor] setStroke];
      [diamond stroke];
    }
}

- (void)drawClip:(VEClip *)clip rect:(NSRect)rect kind:(VETrackKind)kind
{
  BOOL selected = [_selectedClipIDs containsObject: clip.uniqueID];
  /* Dark clips with bright edges and text for those who cannot tell the
   * usual colours apart or read small text on them. */
  BOOL contrast = [[VEPreferences sharedPreferences] highContrast];
  NSRect inner = NSInsetRect(rect, 1, 1);

  NSColor *base = VEClipColor(kind);
  if (contrast)
    base = [NSColor colorWithCalibratedWhite: selected ? 0.2 : 0.0
                                       alpha: 1.0];
  else if (selected)
    base = [base blendedColorWithFraction: 0.3
                              ofColor: [NSColor whiteColor]];
  [base setFill];

  NSBezierPath *path = [NSBezierPath
    bezierPathWithRoundedRect: inner xRadius: 4 yRadius: 4];
  [path fill];
  BOOL missing = _missingFiles[clip.uniqueID] != nil;
  if (missing)
    [self drawStripesInRect: inner];

  VEMediaAsset *asset =
    clip.assetID == nil ? nil : [_project assetWithID: clip.assetID];

  CGFloat textLeft = inner.origin.x + 4;

  /* Thumbnail on the leading edge of visual clips. */
  NSImage *thumbnail = [self thumbnailForAssetID: clip.assetID];
  if (thumbnail != nil && kind != VETrackKindMusic)
    {
      CGFloat thumbHeight = inner.size.height - 4;
      NSSize picture = [thumbnail size];
      CGFloat fullWidth = picture.height > 0
        ? thumbHeight * picture.width / picture.height : 0;
      CGFloat thumbWidth = MIN(fullWidth, inner.size.width - 8);
      if (thumbWidth > 8)
        {
          NSRect thumbRect = NSMakeRect(inner.origin.x + 2,
                                        inner.origin.y + 2,
                                        thumbWidth, thumbHeight);
          /* A clip too short for all of it shows the middle. */
          NSRect part = NSMakeRect(0, 0,
                                   picture.width * thumbWidth / fullWidth,
                                   picture.height);
          part.origin.x = (picture.width - part.size.width) / 2;
          [thumbnail drawInRect: thumbRect
                        fromRect: part
                       operation: NSCompositeSourceOver
                        fraction: 1.0
                  respectFlipped: YES
                           hints: nil];
          textLeft = NSMaxX(thumbRect) + 3;
        }
    }

  /* Waveform for audio-bearing clips; music clips get the full body. */
  if (!clip.isFrozen
      && (kind == VETrackKindMusic || (asset != nil && asset.hasAudio)))
    {
      /* Below the name, which nobody could read on top of it. */
      NSRect below = inner;
      CGFloat nameHeight = [[self clipLabelFont] boundingRectForFont].size.height;
      if (inner.size.height > nameHeight * 2.0)
        {
          below.origin.y += nameHeight;
          below.size.height -= nameHeight;
        }
#if VE_SPEECH
      below.size.height -= [self drawWordsOfClip: clip inRect: inner];
#endif
      [self drawWaveformForClip: clip inRect: below atX: textLeft];
    }

  NSDictionary *labelAttributes = @{
    NSFontAttributeName: [self clipLabelFont],
    NSForegroundColorAttributeName: contrast ? [NSColor yellowColor]
                                             : [NSColor whiteColor]
  };
  NSString *label = [self labelOfClip: clip];
  CGFloat labelWidth = inner.size.width - (textLeft - inner.origin.x) - 8;
  NSRect badgeRect = [self speedBadgeRectForClip: clip inClipRect: rect];
  if (!NSIsEmptyRect(badgeRect))
    labelWidth = NSMinX(badgeRect) - textLeft - 4;
  NSRect voiceRect = [self voiceBadgeRectForClip: clip inClipRect: rect];
  if (!NSIsEmptyRect(voiceRect))
    labelWidth = NSMinX(voiceRect) - textLeft - 4;
  NSString *visible = VETruncatedText(label, labelWidth, labelAttributes);
  if (contrast || missing)
    {
      /* A thumbnail or waveform under the text must not eat into it. */
      NSSize textSize = [visible sizeWithAttributes: labelAttributes];
      [[NSColor blackColor] setFill];
      NSRectFill(NSMakeRect(textLeft - 2, inner.origin.y + 2,
                            textSize.width + 4, textSize.height + 2));
    }
  [visible drawAtPoint: NSMakePoint(textLeft, inner.origin.y + 3)
        withAttributes: labelAttributes];

  [self drawSpeedBadgeForClip: clip inClipRect: rect];
  [self drawVoiceBadgeForClip: clip inClipRect: rect];
  if (clip.muted)
    {
      [@"M" drawAtPoint: NSMakePoint(NSMaxX(inner) - 12,
                                     NSMaxY(inner) - 14)
         withAttributes: labelAttributes];
    }

  [self drawKeyframesOfClip: clip inRect: inner];

  if (selected || contrast)
    {
      /* White is lost on a waveform and on bright pictures. */
      [(selected ? [NSColor yellowColor] : [NSColor whiteColor]) setStroke];
      CGFloat width = contrast ? (selected ? 3.0 : 1.0) : 2.0;
      NSBezierPath *outline = [NSBezierPath
        bezierPathWithRoundedRect: NSInsetRect(inner, width / 2, width / 2)
                            xRadius: 4 yRadius: 4];
      [outline setLineWidth: width];
      [outline stroke];
    }

  if (clip.colorLabelHex != nil && [clip.colorLabelHex length] > 0)
    {
      [[VELook colorFromHex: clip.colorLabelHex] setFill];
      NSRect labelBar = NSMakeRect(rect.origin.x + 1, rect.origin.y + 1, rect.size.width - 2, 4);
      NSBezierPath *labelPath = [NSBezierPath bezierPathWithRoundedRect: labelBar xRadius: 2 yRadius: 2];
      [labelPath fill];
    }
}

/* The peak envelope of a clip as a closed shape: it is mirrored around
 * the middle of the clip, so the sound reads like a waveform rather than
 * a single line, and the mapping walks pixel columns and converts each
 * back to source media time, so zoom never distorts it. Returns nil when
 * no peaks have been read for the clip yet. */
- (NSBezierPath *)waveformPathForClip:(VEClip *)clip
                               inRect:(NSRect)inner
                                  atX:(CGFloat)startX
{
  if (clip.assetID == nil)
    return nil;

  VEMediaAsset *asset = [_project assetWithID: clip.assetID];
  if (!asset)
    return nil;

  /* Reading the file of a long recording again for every drawing would
   * make scrolling stop. */
  NSString *file = asset.fileURL.path;
  VEPeaks *peaks = file != nil ? _waveforms[file] : nil;
  if (peaks == nil)
    {
      peaks = [VEPeaks peaksWithData:
        [[VEWaveformCache sharedCache] waveformDataForAsset: asset]];
      if (peaks == nil && _waveformStore != nil)
        peaks = [_waveformStore peaksOfAssetID: clip.assetID];
      if (peaks != nil && file != nil)
        _waveforms[file] = peaks;
    }
  /* What is heard is the sound that Enhance Voice made of it. */
  if (clip.enhancesVoice)
    {
      NSString *voice = [[VEVoiceCache sharedCache] pathOfRequest:
        [VEVoiceRequest requestForClip: clip inProject: _project]];
      if (voice != nil)
        peaks = [_waveformStore peaksOfSoundFile: voice] ?: peaks;
    }
  if (peaks.count == 0 || peaks.rate <= 0.0)
    return nil;

  NSRect seen = [self visibleRect];
  CGFloat x0 = MAX(MAX(startX, inner.origin.x + 1), floor(NSMinX(seen)) - 2);
  CGFloat x1 = MIN(NSMaxX(inner) - 1, NSMaxX(seen) + 2);
  if (x1 <= x0)
    return nil;

  /* From edge to edge, but for the line around it. */
  CGFloat centerY = NSMidY(inner);
  CGFloat amplitude = MAX(1.0, inner.size.height / 2.0 - 1.5);
  VEClipWaveform *sound =
    [[[VEClipWaveform alloc] initWithClip: clip peaks: peaks] autorelease];

  /* One height for every column of pixels that is in sight: the loudest of
   * the time that it stands for, or a peak between two columns is lost when
   * much of the film is shown. */
  NSUInteger columns = (NSUInteger) (x1 - x0 + 2);
  CGFloat *heights = malloc(columns * sizeof(CGFloat));
  NSUInteger found = 0;
  for (CGFloat x = x0; x <= x1 && found < columns; x += 1.0)
    {
      double level = [sound levelFrom: [_layout timeForX: x]
                                   to: [_layout timeForX: x + 1.0]];
      if (level < 0.0)
        break;
      heights[found++] = (CGFloat) VEWaveformHeight(level) * amplitude;
    }
  if (found < 2)
    {
      free(heights);
      return nil;
    }

  NSBezierPath *path = [NSBezierPath bezierPath];
  [path moveToPoint: NSMakePoint(x0, centerY + heights[0])];
  for (NSUInteger i = 1; i < found; i++)
    [path lineToPoint: NSMakePoint(x0 + i, centerY + heights[i])];
  /* Back along the mirrored half, so the envelope closes into a shape. */
  for (NSInteger i = (NSInteger) found - 1; i >= 0; i--)
    [path lineToPoint: NSMakePoint(x0 + i, centerY - heights[i])];
  free(heights);
  [path closePath];
  return path;
}

- (void)drawWaveformForClip:(VEClip *)clip inRect:(NSRect)inner
                                   atX:(CGFloat)startX
{
  NSBezierPath *path = [self waveformPathForClip: clip
                                          inRect: inner
                                             atX: startX];
  if (path == nil)
    return;
  [[NSColor colorWithCalibratedWhite: 1.0 alpha: 0.45] setFill];
  [path fill];
  [[NSColor colorWithCalibratedWhite: 1.0 alpha: 0.8] setStroke];
  [path setLineWidth: 1.0];
  [path stroke];
}

/* A crossfade band shows both clips blending (an X); a fade band shows one
 * ramp, rising for a fade in and falling for a fade out. */
- (void)drawTransitionBandFrom:(double)start
                            to:(double)end
                         inRow:(NSRect)row
                          rise:(BOOL)rise
                          fall:(BOOL)fall
{
  CGFloat x0 = [_layout xForTime: start];
  CGFloat x1 = [_layout xForTime: end];
  if (x1 - x0 < 2)
    return;
  NSRect band = NSMakeRect(x0, NSMinY(row) + 2, x1 - x0,
                           NSHeight(row) - 4);
  [[NSColor colorWithCalibratedRed: 1.0 green: 0.62 blue: 0.1 alpha: 0.35]
    setFill];
  NSRectFillUsingOperation(band, NSCompositeSourceOver);

  [[NSColor colorWithCalibratedRed: 1.0 green: 0.62 blue: 0.1 alpha: 1.0]
    setStroke];
  NSBezierPath *path = [NSBezierPath bezierPathWithRect:
                                       NSInsetRect(band, 0.5, 0.5)];
  /* Flipped view: the top of the band is its minimum y. */
  if (rise)
    {
      [path moveToPoint: NSMakePoint(NSMinX(band), NSMaxY(band))];
      [path lineToPoint: NSMakePoint(NSMaxX(band), NSMinY(band))];
    }
  if (fall)
    {
      [path moveToPoint: NSMakePoint(NSMinX(band), NSMinY(band))];
      [path lineToPoint: NSMakePoint(NSMaxX(band), NSMaxY(band))];
    }
  [path setLineWidth: 1.0];
  [path stroke];
}

- (void)drawTransitionsInRect:(NSRect)dirtyRect
{
  VETimeline *timeline = [self timeline];
  if (timeline == nil)
    return;
  VETrack *main = timeline.mainTrack;
  for (VETrack *track in [_layout tracksTopToBottom])
    {
      NSArray<VEClip *> *clips = track.clips;
      NSUInteger count = [clips count];
      for (NSUInteger i = 0; i < count; i++)
        {
          VEClip *clip = clips[i];
          NSRect row = [_layout clipRectForClip: clip inTrack: track];
          VETransitionModel *in = clip.transitionIn;
          VETransitionModel *out = clip.transitionOut;
          double length = clip.timelineEnd - clip.timelineStart;
          /* A dip reaches over the cut, by no more than half the clip. */
          if (!NSIntersectsRect(NSInsetRect(row, -row.size.width / 2.0 - 1.0,
                                            0.0), dirtyRect))
            continue;
          if (in != nil && ![in.transitionID isEqual: VETransitionCut])
            [self drawTransitionBandFrom: clip.timelineStart
                                      to: clip.timelineStart
                                          + MIN(in.durationSeconds, length)
                                   inRow: row
                                    rise: YES
                                    fall: NO];
          if (out == nil || [out.transitionID isEqual: VETransitionCut])
            continue;

          /* On the storyline an outgoing transition belongs to the
           * boundary with the next clip: overlapping ones span the
           * overlap, dips are centred on the cut. */
          VEClip *next =
            track == main && i + 1 < count ? clips[i + 1] : nil;
          if (next == nil)
            {
              [self drawTransitionBandFrom: clip.timelineEnd
                                            - MIN(out.durationSeconds, length)
                                        to: clip.timelineEnd
                                     inRow: row
                                      rise: NO
                                      fall: YES];
              continue;
            }
          if ([out overlapsClips])
            [self drawTransitionBandFrom: next.timelineStart
                                      to: clip.timelineEnd
                                   inRow: row
                                    rise: YES
                                    fall: YES];
          else
            {
              double nextLength = next.timelineEnd - next.timelineStart;
              double half = MIN(out.durationSeconds / 2.0,
                                MIN(length, nextLength) / 2.0);
              [self drawTransitionBandFrom: clip.timelineEnd - half
                                        to: clip.timelineEnd + half
                                     inRow: row
                                      rise: YES
                                      fall: YES];
            }
        }
    }
}

- (void)drawGhostRect:(NSRect)rect
{
  if (rect.size.width < 2)
    return;
  [[NSColor colorWithCalibratedWhite: 1.0 alpha: 0.2] setFill];
  NSRectFill(rect);
  [[NSColor whiteColor] setStroke];
  NSBezierPath *outline =
    [NSBezierPath bezierPathWithRoundedRect: NSInsetRect(rect, 0.5, 0.5)
                                      xRadius: 4 yRadius: 4];
  const CGFloat dashes[2] = { 4.0, 3.0 };
  [outline setLineDash: dashes count: 2 phase: 0];
  [outline setLineWidth: 1.0];
  [outline stroke];
}

- (void)drawDragOverlays
{
  if (_dragMode == VEDragModeMove)
    {
      NSDictionary *anchor = [self moveOriginForID: _moveAnchorClipID];
      if (anchor == nil)
        return;

      double anchorStart = [anchor[@"start"] doubleValue];
      double offset = _moveTargetTime - anchorStart;

      for (NSDictionary *origin in _moveOrigins)
        {
          if (![self movesAlong: origin])
            continue;
          double duration = [origin[@"duration"] doubleValue];
          double start = [origin[@"start"] doubleValue] + offset;
          if (start < 0)
            start = 0;
          VETrack *target = [[self timeline] trackWithID: origin[@"trackID"]];
          if (_moveDestTrack != nil
              && [origin[@"id"] isEqualToString: _moveAnchorClipID])
            target = _moveDestTrack;
          if (target == nil)
            continue;

          CGFloat y = [_layout yForTrack: target];
          CGFloat x = [_layout xForTime: start];
          CGFloat w = [_layout widthForDuration: duration];
          [self drawGhostRect: NSMakeRect(x, y + 1, w,
                                          target.effectiveHeight - 2)];
        }
      VETimeline *timeline = [self timeline];
      if (_moveDestTrack == timeline.mainTrack)
        {
          VEClip *held = [timeline clipWithID: _moveAnchorClipID];
          NSArray *along = [self clipIDsMovedAlong];
          NSMutableArray<VEClip *> *moved = [NSMutableArray array];
          for (VEClip *clip in timeline.mainTrack.clips)
            if (clip == held || [along containsObject: clip.uniqueID])
              [moved addObject: clip];
          NSUInteger index = [timeline storylineIndexForClips: moved
                                                       heldBy: held
                                                       atTime: _moveTargetTime];
          [self drawInsertionMarkerAtTime:
                  [timeline timeOfStorylineIndex: index withoutClips: moved]
                                  onTrack: _moveDestTrack];
        }
    }
  else if (_dragMode == VEDragModeTrim && _trimClipID != nil)
    {
      VEClip *clip = [[self timeline] clipWithID: _trimClipID];
      if (clip == nil)
        return;
      VETrack *owner = nil;
      for (VETrack *track in [[self timeline] tracks])
        if ([track.clips containsObject: clip])
          {
            owner = track;
            break;
          }
      if (owner == nil)
        return;
      CGFloat y = [_layout yForTrack: owner];
      CGFloat h = owner.effectiveHeight - 2;
      double originalStart = clip.timelineStart;
      double originalEnd = clip.timelineEnd;
      CGFloat x;
      CGFloat w;
      if (_trimEdge == VETrimEdgeLeft)
        {
          x = [_layout xForTime: _trimPreviewTime];
          w = [_layout xForTime: originalEnd] - x;
        }
      else
        {
          x = [_layout xForTime: originalStart];
          w = [_layout xForTime: _trimPreviewTime] - x;
        }
      [self drawGhostRect: NSMakeRect(x, y + 1, w, h)];
      [self drawReadout: [self trimReadout]
                    atX: [_layout xForTime: _trimPreviewTime]
                  inRow: NSMakeRect(x, y, w, h)];
    }
}

/* The cut something put on the storyline goes to. */
- (void)drawInsertionMarkerAtTime:(double)time onTrack:(VETrack *)track
{
  /* At the beginning of the film it stands beside the track names. */
  CGFloat x = MAX([_layout xForTime: time],
                  [_layout xForTime: 0.0] + 6.5);
  CGFloat y = [_layout yForTrack: track];
  NSRect line = NSMakeRect(x - 1.5, y, 3.0, track.effectiveHeight);
  [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.6] setFill];
  NSRectFillUsingOperation(NSInsetRect(line, -1.0, 0.0),
                           NSCompositeSourceOver);
  [[NSColor colorWithCalibratedRed: 1.0 green: 0.85 blue: 0.2 alpha: 1.0]
    setFill];
  NSRectFill(line);

  /* A point at either end tells it from the playhead and from a selected
   * edge. */
  NSBezierPath *points = [NSBezierPath bezierPath];
  CGFloat bottom = y + track.effectiveHeight;
  [points moveToPoint: NSMakePoint(x - 6.0, y)];
  [points lineToPoint: NSMakePoint(x + 6.0, y)];
  [points lineToPoint: NSMakePoint(x, y + 7.0)];
  [points closePath];
  [points moveToPoint: NSMakePoint(x - 6.0, bottom)];
  [points lineToPoint: NSMakePoint(x + 6.0, bottom)];
  [points lineToPoint: NSMakePoint(x, bottom - 7.0)];
  [points closePath];
  [points fill];
  [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.6] setStroke];
  [points setLineWidth: 1.0];
  [points stroke];
}

/* A small dark label beside an edge that is being dragged. */
- (void)drawReadout:(NSString *)text atX:(CGFloat)x inRow:(NSRect)row
{
  NSDictionary *attributes = @{
    NSFontAttributeName: [NSFont systemFontOfSize: 11],
    NSForegroundColorAttributeName: [NSColor whiteColor]
  };
  NSSize size = [text sizeWithAttributes: attributes];
  NSRect box = NSMakeRect(x + 6.0, NSMidY(row) - size.height / 2.0 - 2.0,
                          size.width + 10.0, size.height + 4.0);
  NSRect seen = [self visibleRect];
  if (NSMaxX(box) > NSMaxX(seen))
    box.origin.x = x - 6.0 - box.size.width;
  [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.8] setFill];
  [[NSBezierPath bezierPathWithRoundedRect: box xRadius: 4 yRadius: 4] fill];
  [text drawAtPoint: NSMakePoint(NSMinX(box) + 5.0, NSMinY(box) + 2.0)
     withAttributes: attributes];
}

- (void)drawDropIndicator
{
  if (_dropTrack == nil)
    return;
  CGFloat y = [_layout yForTrack: _dropTrack];
  CGFloat h = _dropTrack.effectiveHeight;
  NSRect row = NSMakeRect(0, y, self.bounds.size.width, h);
  [[NSColor colorWithCalibratedWhite: 1.0 alpha: 0.15] setFill];
  NSRectFill(row);

  [self drawInsertionMarkerAtTime: _dropTime onTrack: _dropTrack];
}

#pragma mark - Subtitles

- (NSString *)selectedSubtitleID
{
  return _selectedSubtitleID;
}

- (void)setSelectedSubtitleID:(NSString *)subtitleID
{
  if (_selectedSubtitleID == subtitleID)
    return;
  [_selectedSubtitleID release];
  _selectedSubtitleID = [subtitleID copy];
  [self setNeedsDisplay: YES];
}

- (VESubtitle *)selectedSubtitle
{
  for (VESubtitle *subtitle in _project.subtitles)
    if ([subtitle.uniqueID isEqualToString: _selectedSubtitleID])
      return subtitle;
  return nil;
}

- (NSRect)rectForSubtitle:(VESubtitle *)subtitle
{
  NSRect row = [self subtitleRow];
  CGFloat left = [_layout xForTime: subtitle.startTime];
  CGFloat width = [_layout xForTime: subtitle.endTime] - left;
  return NSMakeRect(left, NSMinY(row) + 1.0, MAX(width, 3.0),
                    NSHeight(row) - 2.0);
}

- (VESubtitle *)subtitleAtPoint:(NSPoint)point
{
  VESubtitle *found = nil;
  if (NSPointInRect(point, [self subtitleRow]))
    for (VESubtitle *subtitle in _project.subtitles)
      if (NSPointInRect(point, [self rectForSubtitle: subtitle]))
        found = subtitle;       /* what is drawn last is on top */
  return found;
}

- (void)selectSubtitle:(VESubtitle *)subtitle opens:(BOOL)opens
{
  if ([_selectedClipIDs count] > 0)
    {
      [self deselectAll];
      [self notifySelectionChanged];
    }
  self.selectedSubtitleID = subtitle.uniqueID;
  if (subtitle != nil
      && [_delegate respondsToSelector:
            @selector(timelineView:didSelectSubtitleWithID:opens:)])
    [_delegate timelineView: self
    didSelectSubtitleWithID: subtitle.uniqueID
                      opens: opens];
}

- (void)clickOnSubtitles:(NSEvent *)event at:(NSPoint)p
{
  if (p.x < NSMinX([self visibleRect]) + [self headerWidth])
    return;
  [self selectSubtitle: [self subtitleAtPoint: p]
                 opens: event.clickCount == 2];
}

- (void)drawSubtitlesInRect:(NSRect)dirtyRect
{
  NSRect row = [self subtitleRow];
  if (NSHeight(row) <= 0.0)
    return;
  /* The gap below it too: a track may be scrolled underneath. */
  [[NSColor colorWithCalibratedWhite: 0.90 alpha: 1.0] setFill];
  NSRectFill(NSMakeRect(0.0, NSMinY(row), NSWidth(row),
                        [self rowsTop] - NSMinY(row)));

  NSMutableParagraphStyle *cut = [[NSMutableParagraphStyle new] autorelease];
  [cut setLineBreakMode: NSLineBreakByTruncatingTail];
  NSDictionary *attributes = @{
    NSFontAttributeName: [self clipLabelFont],
    NSForegroundColorAttributeName:
      [NSColor colorWithCalibratedWhite: 0.1 alpha: 1.0],
    NSParagraphStyleAttributeName: cut
  };
  for (VESubtitle *subtitle in _project.subtitles)
    {
      NSRect rect = [self rectForSubtitle: subtitle];
      if (!NSIntersectsRect(rect, dirtyRect))
        continue;
      BOOL selected =
        [subtitle.uniqueID isEqualToString: _selectedSubtitleID];
      NSRect box = NSInsetRect(rect, 0.5, 0.5);
      NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect: box
                                                          xRadius: 3
                                                          yRadius: 3];
      [[NSColor colorWithCalibratedRed: 0.98 green: 0.94 blue: 0.72
                                 alpha: 1.0] setFill];
      [path fill];
      [(selected
        ? [NSColor colorWithCalibratedRed: 0.24 green: 0.42 blue: 0.76
                                    alpha: 1.0]
        : [NSColor colorWithCalibratedWhite: 0.0 alpha: 0.35]) setStroke];
      [path setLineWidth: selected ? 2.0 : 1.0];
      [path stroke];

      /* Several lines stand in the row as one. */
      NSString *text = [[subtitle.text componentsSeparatedByCharactersInSet:
        [NSCharacterSet newlineCharacterSet]] componentsJoinedByString: @" "];
      CGFloat height = [text sizeWithAttributes: attributes].height;
      NSRect inside = NSInsetRect(rect, 5.0, 0.0);
      inside.origin.y = NSMidY(rect) - height / 2.0;
      inside.size.height = height;
      if (NSWidth(inside) > 12.0)
        [text drawInRect: inside withAttributes: attributes];
    }
}

- (void)drawSubtitleHeader
{
  NSRect header = [self subtitleRow];
  if (NSHeight(header) <= 0.0)
    return;
  header.origin.x = NSMinX([self visibleRect]);
  header.size.width = [self headerWidth];
  header.size.height = [self rowsTop] - NSMinY(header);
  [[NSColor colorWithCalibratedWhite: 0.88 alpha: 1.0] setFill];
  NSRectFill(header);
  NSString *name = _(@"Subtitles");
  NSDictionary *attributes = @{
    NSFontAttributeName: [NSFont boldSystemFontOfSize: 10],
    NSForegroundColorAttributeName:
      [NSColor colorWithCalibratedWhite: 0.15 alpha: 1.0]
  };
  [name drawAtPoint: NSMakePoint(NSMinX(header) + 8.0, NSMinY(header) + 3.0)
     withAttributes: attributes];
}

#pragma mark - Markers

- (NSString *)selectedMarkerID
{
  return _selectedMarkerID;
}

- (void)setSelectedMarkerID:(NSString *)markerID
{
  if (_selectedMarkerID == markerID)
    return;
  [_selectedMarkerID release];
  _selectedMarkerID = [markerID copy];
  [self setNeedsDisplay: YES];
}

/* Half the width of a marker's diamond; also how far beside it still
 * counts as hitting it. */
static const CGFloat kMarkerHalfWidth = 6.0;

- (NSRect)rectForMarker:(VETimelineMarker *)marker
{
  CGFloat x = [_layout xForTime:
    ([_dragMarkerID isEqualToString: marker.uniqueID]
      && _dragMode == VEDragModeMarker) ? _dragMarkerTime : marker.time];
  NSRect ruler = [self rulerRect];
  return NSMakeRect(x - kMarkerHalfWidth, NSMinY(ruler) + 2,
                    2 * kMarkerHalfWidth, NSHeight(ruler) - 4);
}

- (NSString *)markerIDAtPoint:(NSPoint)point
{
  for (VETimelineMarker *marker in [[self timeline] markersInTimeOrder])
    {
      if (NSPointInRect(point, [self rectForMarker: marker]))
        return marker.uniqueID;
    }
  return nil;
}

- (void)finishMarkerDrag
{
  NSString *markerID = [[_dragMarkerID retain] autorelease];
  double time = _dragMarkerTime;
  [_dragMarkerID release];
  _dragMarkerID = nil;
  _dragMode = VEDragModeNone;
  [self setNeedsDisplay: YES];
  if (markerID == nil)
    return;
  /* A click that did not drag the marker anywhere is no edit. */
  VETimelineMarker *marker = [[self timeline] markerWithID: markerID];
  if (marker != nil && fabs(marker.time - time) < 1e-9)
    return;
  if ([_delegate respondsToSelector:
        @selector(timelineView:requestMoveMarkerWithID:toTime:)])
    [_delegate timelineView: self requestMoveMarkerWithID: markerID
                     toTime: time];
}

/* A diamond on the ruler with its label beside it, in the marker's own
 * colour; the selected one is outlined so it can be told apart. */
- (void)drawMarkers
{
  NSDictionary *labelAttributes = @{
    NSFontAttributeName: [NSFont systemFontOfSize: 9],
    NSForegroundColorAttributeName:
      [NSColor colorWithCalibratedWhite: 0.2 alpha: 1.0]
  };
  for (VETimelineMarker *marker in [[self timeline] markersInTimeOrder])
    {
      NSRect rect = [self rectForMarker: marker];
      CGFloat midX = NSMidX(rect);
      /* The upper half; the times are in the lower one. */
      CGFloat midY = NSMinY(rect) + kMarkerHalfWidth;
      NSBezierPath *diamond = [NSBezierPath bezierPath];
      [diamond moveToPoint: NSMakePoint(midX, midY - kMarkerHalfWidth)];
      [diamond lineToPoint: NSMakePoint(midX + kMarkerHalfWidth, midY)];
      [diamond lineToPoint: NSMakePoint(midX, midY + kMarkerHalfWidth)];
      [diamond lineToPoint: NSMakePoint(midX - kMarkerHalfWidth, midY)];
      [diamond closePath];
      [(marker.color ?: [NSColor colorWithCalibratedRed: 0.95
                                                  green: 0.75
                                                   blue: 0.15
                                                  alpha: 1.0]) setFill];
      [diamond fill];
      if ([marker.uniqueID isEqualToString: _selectedMarkerID])
        {
          [[NSColor blackColor] setStroke];
          [diamond setLineWidth: 1.5];
          [diamond stroke];
        }
      if ([marker.label length] > 0)
        {
          NSSize size = [marker.label sizeWithAttributes: labelAttributes];
          [marker.label drawAtPoint:
                          NSMakePoint(midX + kMarkerHalfWidth + 2,
                                      midY - size.height / 2.0)
                     withAttributes: labelAttributes];
        }
    }
}

- (void)drawRulerArea
{
  NSRect rulerRect = [self rulerRect];
  CGFloat rulerY = NSMinY(rulerRect);
  CGFloat rulerH = NSHeight(rulerRect);

  /* Boundary between the ruler and the tracks: light backdrops both, a
   * thin line separates them. */
  [[NSColor colorWithCalibratedWhite: 0.93 alpha: 1.0] setFill];
  NSRectFill(rulerRect);
  [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.15] setStroke];
  NSBezierPath *sep = [NSBezierPath bezierPath];
  [sep moveToPoint: NSMakePoint(0, rulerY + rulerH - 0.5)];
  [sep lineToPoint: NSMakePoint(self.bounds.size.width,
                                rulerY + rulerH - 0.5)];
  [sep setLineWidth: 1.0];
  [sep stroke];

  double step = [_layout rulerTickInterval];
  double visibleStart = [_layout timeForX: NSMinX([self visibleRect]) - 60.0];
  double visibleEnd = [_layout timeForX: NSMaxX([self visibleRect])];
  double tick0 = floor(visibleStart / step) * step;

  NSDictionary *labelAttrs = @{
    NSFontAttributeName: [NSFont systemFontOfSize: 9],
    NSForegroundColorAttributeName:
      [NSColor colorWithCalibratedWhite: 0.25 alpha: 1.0]
  };

  for (double t = tick0; t <= visibleEnd + step; t += step)
    {
      CGFloat x = [_layout xForTime: t];
      if (x < -50.0 || x > self.bounds.size.width + 50.0)
        continue;

      [[NSColor colorWithCalibratedWhite: 0.55 alpha: 1.0] setFill];
      NSRectFill(NSMakeRect(x, rulerY + 14, 1, rulerH - 14));

      NSInteger total = (NSInteger) (t + 0.0005);
      NSString *label;
      if (total >= 3600)
        label = [NSString stringWithFormat: @"%ld:%02ld:%02ld",
                          (long) total / 3600, (long) (total / 60) % 60,
                          (long) total % 60];
      else
        label = [NSString stringWithFormat: @"%ld:%02ld",
                          (long) total / 60, (long) total % 60];
      [label drawAtPoint: NSMakePoint(x + 3, rulerY + 16)
          withAttributes: labelAttrs];
    }
}

/* The range on the ruler. */
- (NSRect)markedRangeRect
{
  VETimeRange *range = [self markedRange];
  if (range == nil)
    return NSZeroRect;
  CGFloat start = [_layout xForTime: range.startTime];
  return NSMakeRect(start, NSMinY([self rulerRect]),
                    [_layout xForTime: [range endTime]] - start,
                    [_layout rulerHeight] - 1.0);
}

/* The tracks below the range get its colour, as all of them are cut. */
- (void)drawMarkedRange
{
  NSRect range = [self markedRangeRect];
  if (NSIsEmptyRect(range))
    return;
  range.origin.y = NSMaxY([self rulerRect]);
  range.size.height = NSMaxY([self bounds]) - NSMinY(range);
  /* Dark enough to be seen on the blue clips, too. */
  [[NSColor colorWithCalibratedRed: 0.05 green: 0.15 blue: 0.5
                             alpha: 0.25] setFill];
  NSRectFillUsingOperation(range, NSCompositeSourceOver);
  [[NSColor colorWithCalibratedRed: 0.05 green: 0.15 blue: 0.5
                             alpha: 0.8] setFill];
  NSRectFillUsingOperation(NSMakeRect(NSMinX(range), NSMinY(range), 1.0,
                                      NSHeight(range)),
                           NSCompositeSourceOver);
  NSRectFillUsingOperation(NSMakeRect(NSMaxX(range) - 1.0, NSMinY(range),
                                      1.0,
                                      NSHeight(range)),
                           NSCompositeSourceOver);
}

/* A bracket at each point that is set, and a band between them. */
- (void)drawInAndOutPoints
{
  NSColor *color = [NSColor colorWithCalibratedRed: 0.24 green: 0.42
                                              blue: 0.76 alpha: 1.0];
  [[color colorWithAlphaComponent: 0.28] setFill];
  NSRectFillUsingOperation([self markedRangeRect], NSCompositeSourceOver);

  CGFloat top = NSMinY([self rulerRect]) + 1.0;
  CGFloat height = [_layout rulerHeight] - 2.0;
  [color setFill];
  for (int side = 0; side < 2; side++)
    {
      double time = side == 0 ? _inPoint : _outPoint;
      if (isnan(time))
        continue;
      CGFloat x = [_layout xForTime: time];
      CGFloat foot = side == 0 ? x : x - 6.0;
      NSRectFill(NSMakeRect(side == 0 ? x : x - 2.0, top, 2.0, height));
      NSRectFill(NSMakeRect(foot, top, 6.0, 2.0));
      NSRectFill(NSMakeRect(foot, top + height - 2.0, 6.0, 2.0));
    }
}

/* The line and its handle, with room for soft edges. */
- (NSRect)playheadStrip
{
  CGFloat x = floor([_layout xForTime: _playheadTime]);
  return NSMakeRect(x - 7.0, 0.0, 15.0, NSHeight([self bounds]));
}

- (void)drawPlayhead
{
  CGFloat x = [_layout xForTime: _playheadTime];
  [[NSColor colorWithCalibratedRed: 0.85 green: 0.15 blue: 0.1 alpha: 1.0]
    setFill];
  NSRect ruler = [self rulerRect];
  CGFloat foot = NSMaxY(ruler);
  NSRectFill(NSMakeRect(x, foot - 1.0, 1.5, NSMaxY([self bounds]) - foot));

  /* The handle on the ruler, which is dragged to scrub, points at the frame
   * the line stands on. */
  CGFloat middle = x + 0.75;
  CGFloat half = 5.0;
  NSBezierPath *handle = [NSBezierPath bezierPath];
  [handle moveToPoint: NSMakePoint(middle - half, foot - 15.0)];
  [handle lineToPoint: NSMakePoint(middle + half, foot - 15.0)];
  [handle lineToPoint: NSMakePoint(middle + half, foot - 6.0)];
  [handle lineToPoint: NSMakePoint(middle, foot)];
  [handle lineToPoint: NSMakePoint(middle - half, foot - 6.0)];
  [handle closePath];
  [handle fill];
}

- (void)drawRubberBand
{
  [[NSColor colorWithCalibratedRed: 0.2 green: 0.4 blue: 0.8 alpha: 0.15]
    setFill];
  NSRectFill(_rubberBandRect);
  [[NSColor colorWithCalibratedRed: 0.2 green: 0.4 blue: 0.8 alpha: 0.8]
    setStroke];
  [NSBezierPath strokeRect: _rubberBandRect];
}

@end
