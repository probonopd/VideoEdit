/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ViewerController.h"
#import "VEIcon.h"
#import "VELook.h"
#import "VETimecode.h"

#import "VEMediaEngine.h"
#import "VEMLTEngine.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VEClip.h"
#import "VETimeline.h"
#import "VEMediaAsset.h"
#import "VETimeRange.h"
#import "VEViewerFrameView.h"
#import "VETransportBar.h"

/* Borderless windows cannot become key by default, so fullscreen would be
 * deaf to Escape; this subclass exists purely to lift both restrictions. */
@interface ViewerController (FullScreen)
- (void)exitFullscreen;
- (void)showFullscreenBar;
@end

@interface VEBorderlessWindow : NSWindow
{
  __unsafe_unretained ViewerController *_viewer;
}
@property (nonatomic, assign) ViewerController *viewer;
@end

@implementation VEBorderlessWindow
@synthesize viewer = _viewer;

- (BOOL)canBecomeKeyWindow
{
  return YES;
}

- (BOOL)canBecomeMainWindow
{
  return YES;
}

- (void)keyDown:(NSEvent *)event
{
  if ([[event charactersIgnoringModifiers] isEqualToString: @"\e"])
    {
      [_viewer exitFullscreen];
      return;
    }
  [super keyDown: event];
}

- (void)sendEvent:(NSEvent *)event
{
  NSEventType type = [event type];
  if (type == NSMouseMoved || type == NSLeftMouseDown
      || type == NSLeftMouseDragged)
    {
      [_viewer showFullscreenBar];
    }
  [super sendEvent: event];
}

@end

/* The ground of the controls that lie over the picture in full screen. */
@interface VEFullscreenBar : NSView
@end

@implementation VEFullscreenBar

- (void)drawRect:(NSRect)dirtyRect
{
  (void)dirtyRect;
  NSBezierPath *shape =
    [NSBezierPath bezierPathWithRoundedRect: [self bounds]
                                    xRadius: 8.0 yRadius: 8.0];
  [[[NSColor windowBackgroundColor] colorWithAlphaComponent: 0.92] set];
  [shape fill];
}

@end

/* The transport shows timecode, so that what the viewer says and what
 * the inspector says are the same kind of time. */
static NSString *VEFormatClock(double seconds, double fps)
{
  return [VETimecode stringFromSeconds: seconds fps: fps];
}

/* Still images have no duration in the model (SPEC 21); give them a fixed
 * preview length so scrubbing/playing them in source mode works at all. */
static const double kImagePreviewSeconds = 5.0;

/* Layout metrics follow AppearanceMetrics.h values from the eau theme. */
static const CGFloat kBarHeight = 28.0;
static const CGFloat kButtonHeight = 20.0;
static const CGFloat kProblemHeight = 18.0;
static const CGFloat kControlGap = 12.0;
static const CGFloat kEdgePadding = 8.0;
/* Wide enough for two timecodes with a slash between them. */
static const CGFloat kTimeFieldWidth = 190.0;
static const CGFloat kVolumeSliderWidth = 90.0;
static const CGFloat kTransportButtonWidth = 34.0;
static const CGFloat kPlayButtonWidth = 48.0;
static const CGFloat kTransportGap = 4.0;
static const CGFloat kRangeButtonWidth = 64.0;
static const CGFloat kSpeakerSide = 16.0;
static const CGFloat kFullscreenBarWidth = 640.0;
/* How long the controls stay in full screen after the pointer rests. */
static const NSTimeInterval kFullscreenBarSeconds = 3.0;

@interface ViewerController () <VEViewerDropTarget, VEViewerKeyTarget>
- (void)playTick:(NSTimer *)timer;
- (void)adaptPreviewToFrameTime:(double)seconds;
- (void)showPictureAtPosition:(double)seconds;
- (void)showMomentSoon;
- (void)gotoBeginning:(id)sender;
- (void)stepBackward:(id)sender;
- (void)togglePlayPause:(id)sender;
- (void)stepForward:(id)sender;
- (void)gotoEnd:(id)sender;
- (void)seekChanged:(id)sender;
- (double)frameNearest:(double)time;
- (void)volumeChanged:(id)sender;
- (void)toggleFullscreen:(id)sender;
- (void)setInPointAction:(id)sender;
- (void)setOutPointAction:(id)sender;
- (void)addAssetToTimelineAction:(id)sender;
- (VEViewerFrameView *)frameView;
- (void)updateInOutButtons;
@end

NSString * const VEViewerPlaybackStateDidChangeNotification =
  @"VEViewerPlaybackStateDidChangeNotification";

@implementation ViewerController
{
  /* Engine is retained whether injected or lazily created here. */
  NSView *_rootView;
  NSView *_stageView;
  VEViewerFrameView *_frameView;
  NSView *_transportBar;
  NSButton *_beginButton;
  NSButton *_backButton;
  NSButton *_playButton;
  NSButton *_forwardButton;
  NSButton *_endButton;
  VETransportBar *_seekBar;
  NSTextField *_timeField;
  NSImageView *_speakerView;
  NSSlider *_volumeSlider;
  NSButton *_fullscreenButton;
  NSView *_inOutBar;
  NSButton *_setInButton;
  NSButton *_setOutButton;
  NSTextField *_rangeField;
  NSButton *_addToTimelineButton;
  /* Says above the picture why there is none, or no sound. */
  NSTextField *_problemField;

  BOOL _sourceMode;
  double _position;
  double _duration;
  double _inPoint;
  double _outPoint;
  BOOL _inPointSet;
  BOOL _outPointSet;
  /* What was marked with Set In and Set Out, by asset ID. */
  NSMutableDictionary<NSString *, VETimeRange *> *_markedRanges;
  double _volume;
  BOOL _muted;

  NSTimer *_playTimer;
  NSInteger _playDirection;     /* 1 or -1 */
  double _playbackStartPosition;
  NSDate *_playbackStartWall;
  long _playedFrame;            /* the last one shown, -1 before the first */
  double _playedFollowers;      /* when the playhead moved along last */
  double _previewScale;         /* 1 is the full preview; less in playback */
  double _frameSeconds;         /* what the last frames took at this scale */
  int _framesTimed;
  double _fullerSeconds;        /* and what they took one scale before */
  BOOL _previewScaleSettled;    /* a coarser picture does not help */

  VEBorderlessWindow *_fullscreenWindow;
  /* Under the picture in full screen, with the seek bar and the transport. */
  NSView *_fullscreenBar;
  VEMediaAsset *_currentAsset;

  /* See -showForNow:atTime:. */
  id <VEMediaEngine> _momentEngine;
  VEProject *_momentProject;
  double _momentTime;
  BOOL _momentIsDue;
  BOOL _showsMoment;
}

@synthesize delegate = _delegate;

- (instancetype)init
{
  self = [super init];
  if (self)
    {
      _previewScale = 1.0;
      _volume = 1.0;
      _engine = nil;
      _markedRanges = [[NSMutableDictionary alloc] init];
      [self buildInterface];
    }
  return self;
}

- (void)dealloc
{
  [self shutdown];
  [_currentAsset release];
  [_markedRanges release];
  [_engine release];
  [_rootView release];
  [_frameView release];         // our own claim from buildInterface
  [_playbackStartWall release];
  [super dealloc];
}

#pragma mark - Public API

- (NSView *)view
{
  return _rootView;
}

- (double)position
{
  return _position;
}

- (void)setEngine:(id <VEMediaEngine>)engine
{
  if (_engine == engine)
    return;
  [_engine release];
  _engine = [engine retain];
}

- (void)showAsset:(VEMediaAsset *)asset
{
  [self pausePlayback];

  if (_fullscreenWindow)
    [self exitFullscreen];

  if (asset == nil)
    {
      [_currentAsset release];
      _currentAsset = nil;
      return;
    }

  [_currentAsset release];
  _currentAsset = [asset retain];
  [self ensureEngine];

  /* Source preview runs through a throwaway single-clip project: the
   * engine facade only understands projects, and building one per asset
   * keeps the real edit state untouched (non-destructive per SPEC 8). */
  VEProject *tempProject = [[VEProject alloc] init];
  [tempProject addAsset: asset];

  VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
  double length = asset.durationSeconds > 0.0 ? asset.durationSeconds
                                              : kImagePreviewSeconds;
  clip.sourceIn = 0.0;
  clip.sourceOut = length;
  [tempProject.timeline appendClipsToMain: @[ clip ]];

  NSError *error = nil;
  if (![_engine synchronizeWithProject: tempProject error: &error])
    {
      NSLog(@"ViewerController: could not open %@ for preview (%@)",
            asset.name, error.localizedDescription);
      [tempProject release];
      /* The film that was there is gone from the engine too. */
      _sourceMode = YES;
      _duration = 0.0;
      _position = 0.0;
      _inPoint = 0.0;
      _outPoint = 0.0;
      _inPointSet = NO;
      _outPointSet = NO;
      [self showRangeControls: YES];
      [self updateTransportRange];
      [self renderAtPosition: _position];
      [self updateControlStates];
      [self updateInOutButtons];
      return;
    }

  _sourceMode = YES;
  _duration = [self durationOfFilm];
  _position = 0.0;
  _inPointSet = NO;
  _outPointSet = NO;
  _inPoint = 0.0;
  _outPoint = _duration;
  VETimeRange *marked = _markedRanges[asset.uniqueID];
  if (marked != nil)
    {
      _inPoint = marked.startTime;
      _outPoint = MIN(marked.endTime, _duration);
      _inPointSet = _inPoint > 0.0;
      _outPointSet = _outPoint < _duration;
    }

  [tempProject release];

  [self showRangeControls: YES];
  [self updateTransportRange];
  [self renderAtPosition: _position];
  [self updateControlStates];
  [self updateInOutButtons];
  [self notifyRangeChanged];
}

/* The engine keeps one black frame for a film with nothing in it. */
- (double)durationOfFilm
{
  double duration = [_engine duration];
  return duration * [_engine frameRate] > 1.5 ? duration : 0.0;
}

- (void)showTimelineAtTime:(double)seconds
{
  [self pausePlayback];

  if (_fullscreenWindow)
    [self exitFullscreen];

  [self ensureEngine];
  _sourceMode = NO;
  _duration = [self durationOfFilm];
  _position = MIN(MAX(seconds, 0.0), _duration);
  _inPoint = 0.0;
  _outPoint = _duration;

  [self showRangeControls: NO];
  [self updateTransportRange];
  [self renderAtPosition: _position];
  [self updateControlStates];
  [self updateInOutButtons];
}

- (void)timelineDidChange
{
  if (_sourceMode)
    return;
  _duration = [self durationOfFilm];
  _outPoint = _duration;
  _position = MIN(_position, _duration);
  [self updateTransportRange];
  [self updateControlStates];
  /* What finishes in the background brings a change too, also while an edge
   * is dragged: its picture stays until that is over. */
  if (_showsMoment)
    [self showMomentSoon];
  else if (![self isPlaying])
    [self renderAtPosition: _position];
}

- (double)inPoint
{
  return _inPoint;
}

- (double)outPoint
{
  return _outPoint;
}

- (VETimeRange *)currentInOutRange
{
  return [VETimeRange rangeWithStartTime: _inPoint
                                duration: _outPoint - _inPoint];
}

- (VETimeRange *)markedRangeForAsset:(VEMediaAsset *)asset
{
  return _markedRanges[asset.uniqueID];
}

/* Kept for as long as the project is open, so that the media can be added
 * again, or its marks moved, after the viewer showed something else. */
- (void)rememberMarkedRange
{
  NSString *assetID = _currentAsset.uniqueID;
  if ((_inPointSet || _outPointSet) && _outPoint > _inPoint)
    _markedRanges[assetID] = [self currentInOutRange];
  else
    [_markedRanges removeObjectForKey: assetID];
}

- (BOOL)hasInOrOutPoint
{
  return _sourceMode && (_inPointSet || _outPointSet);
}

- (void)clearInAndOut
{
  if (!_sourceMode)
    return;
  _inPointSet = _outPointSet = NO;
  _inPoint = 0.0;
  _outPoint = _duration;
  [self rememberMarkedRange];
  [self updateRangeDisplay];
  [self updateInOutButtons];
  [self notifyRangeChanged];
}

- (BOOL)showsAsset
{
  return _sourceMode;
}

- (VEMediaAsset *)currentAsset
{
  return _currentAsset;
}

- (void)shutdown
{
  [self pausePlayback];
  [self forgetMoment];
  if (_fullscreenWindow)
    [self exitFullscreen];
  [[NSNotificationCenter defaultCenter] removeObserver: self];
}

#pragma mark - Interface building

- (NSButton *)transportButtonWithTitle:(NSString *)title
                                action:(SEL)action
                               toolTip:(NSString *)toolTip
                                 width:(CGFloat)width
{
  NSButton *button =
    [[NSButton alloc] initWithFrame:
      NSMakeRect(0, (kBarHeight - kButtonHeight) / 2, width, kButtonHeight)];
  [button setTitle: title];
  [button setButtonType: NSMomentaryLightButton];
  [button setBezelStyle: [VELook pushButtonBezelStyle]];
  [button setFont: [NSFont systemFontOfSize: 11]];
  /* Widths are planned for English; a longer translation must not be cut. */
  if ([[button cell] cellSize].width > width)
    [button setFrameSize: NSMakeSize(ceil([[button cell] cellSize].width),
                                     kButtonHeight)];
  [button setTarget: self];
  [button setAction: action];
  [button setToolTip: toolTip];
  return button;
}

/* The title is not shown; it is what the button is called by whoever cannot
 * see the icon. */
- (NSButton *)transportButtonWithIcon:(NSString *)icon
                                title:(NSString *)title
                               action:(SEL)action
                              toolTip:(NSString *)toolTip
                                width:(CGFloat)width
{
  NSButton *button = [self transportButtonWithTitle: title
                                             action: action
                                            toolTip: toolTip
                                              width: width];
  [button setImage: [VEIcon buttonIconNamed: icon]];
  [button setImagePosition: NSImageOnly];
  [button setFrameSize: NSMakeSize(width, kButtonHeight)];
  return button;
}

- (NSTextField *)nonEditableLabelWithFrame:(NSRect)frame
{
  NSTextField *field = [[NSTextField alloc] initWithFrame: frame];
  [field setEditable: NO];
  [field setSelectable: NO];
  [field setBezeled: NO];
  [field setBordered: NO];
  [field setDrawsBackground: NO];
  [field setAlignment: NSTextAlignmentCenter];
  [field setFont: [NSFont systemFontOfSize: 11]];
  [field setStringValue: @"00:00 / 00:00"];
  return field;
}

- (void)buildInterface
{
  NSRect initial = NSMakeRect(0, 0, 480, 320);
  _rootView = [[NSView alloc] initWithFrame: initial];

  /* Stage hosts the frame view so fullscreen can swap the frame view out
   * and back without disturbing the bars' layout bookkeeping. */
  _stageView = [[NSView alloc] initWithFrame: NSMakeRect(0, 2 * kBarHeight,
                                                         480, 320 - 2 * kBarHeight)];
  [_stageView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [_rootView addSubview: _stageView];
  [_stageView release];

  _frameView = [[VEViewerFrameView alloc]
    initWithFrame: [_stageView bounds]];
  [_frameView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  _frameView.dropTarget = self;
  _frameView.keyTarget = self;   // arrow-key frame stepping
  [_frameView retain];          // our ivar claim; hierarchy holds another
  [_stageView addSubview: _frameView];

  _problemField = [self nonEditableLabelWithFrame:
    NSMakeRect(0, 320 - kProblemHeight, 480, kProblemHeight)];
  [_problemField setStringValue: @""];
  [_problemField setFont: [NSFont boldSystemFontOfSize: 11]];
  [_problemField setTextColor: [NSColor colorWithCalibratedRed: 0.7 green: 0.1
                                                          blue: 0.1 alpha: 1.0]];
  [[_problemField cell] setLineBreakMode: NSLineBreakByTruncatingTail];
  [_problemField setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
  [_problemField setHidden: YES];
  [_rootView addSubview: _problemField];
  [_problemField release];

  _transportBar = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 480,
                                                            kBarHeight)];
  [_transportBar setAutoresizingMask: NSViewWidthSizable];
  [_rootView addSubview: _transportBar];
  [_transportBar release];

  /* Seek row: a full-width scrubber sitting directly under the video,
   * above the in/out buttons. Always visible (SPEC 25). */
  _seekBar = [[VETransportBar alloc]
    initWithFrame: NSMakeRect(0, 2 * kBarHeight, 480, kBarHeight)];
  [_seekBar setMinValue: 0.0];
  [_seekBar setMaxValue: 0.0];
  [_seekBar setTarget: self];
  [_seekBar setAction: @selector(seekChanged:)];
  [_seekBar setAutoresizingMask: NSViewWidthSizable];
  [_seekBar setToolTip: _(@"Drag the playhead to look through the film")];
  [_rootView addSubview: _seekBar];
  [_seekBar release];

  _beginButton = [self transportButtonWithIcon: @"go-start"
                                         title: _(@"Go to Start")
                                        action: @selector(gotoBeginning:)
                                       toolTip: _(@"Go to Start (Home)")
                                         width: kTransportButtonWidth];
  _backButton = [self transportButtonWithIcon: @"step-back"
                                        title: _(@"Previous Frame")
                                       action: @selector(stepBackward:)
                                      toolTip: _(@"Previous Frame (Left Arrow)")
                                        width: kTransportButtonWidth];
  _playButton = [self transportButtonWithIcon: @"viewer-play"
                                        title: _(@"Play")
                                       action: @selector(togglePlayPause:)
                                      toolTip: _(@"Play or Pause (Space)")
                                        width: kPlayButtonWidth];
  _forwardButton = [self transportButtonWithIcon: @"step-forward"
                                           title: _(@"Next Frame")
                                          action: @selector(stepForward:)
                                         toolTip: _(@"Next Frame (Right Arrow)")
                                           width: kTransportButtonWidth];
  _endButton = [self transportButtonWithIcon: @"go-end"
                                       title: _(@"Go to End")
                                      action: @selector(gotoEnd:)
                                     toolTip: _(@"Go to End (End)")
                                       width: kTransportButtonWidth];
  _fullscreenButton = [self transportButtonWithIcon: @"fullscreen"
                                              title: _(@"Full Screen")
                                             action: @selector(toggleFullscreen:)
                                            toolTip: _(@"Full Screen (⇧⌘F)")
                                              width: kTransportButtonWidth];

  _timeField = [self nonEditableLabelWithFrame:
                         NSMakeRect(0, 5, kTimeFieldWidth, 18)];
  [_timeField setAlignment: NSTextAlignmentLeft];

  _volumeSlider = [[NSSlider alloc]
    initWithFrame: NSMakeRect(0, 4, kVolumeSliderWidth, kButtonHeight)];
  [_volumeSlider setMinValue: 0.0];
  [_volumeSlider setMaxValue: 1.0];
  [_volumeSlider setDoubleValue: 1.0];
  [_volumeSlider setContinuous: YES];
  [_volumeSlider setTarget: self];
  [_volumeSlider setAction: @selector(volumeChanged:)];
  _volumeSlider.toolTip = _(@"How loud the film plays here. The film itself and the export stay as they are.");

  _speakerView = [[NSImageView alloc] initWithFrame:
    NSMakeRect(0, (kBarHeight - kSpeakerSide) / 2, kSpeakerSide, kSpeakerSide)];
  [_speakerView setImage: [VEIcon buttonIconNamed: @"speaker"]];
  [_speakerView setToolTip: [_volumeSlider toolTip]];

  NSArray *barControls = @[ _beginButton, _backButton, _playButton,
                            _forwardButton, _endButton, _fullscreenButton,
                            _timeField, _speakerView, _volumeSlider ];
  for (NSView *control in barControls)
    {
      [_transportBar addSubview: control];
      [control release];
    }

  /* What is shown, the film or media from the library, with the range
   * controls beside it for media. The row is always there: the picture must
   * not change its size with every click on a clip. */
  _inOutBar = [[NSView alloc] initWithFrame: NSMakeRect(0, kBarHeight, 480,
                                                        kBarHeight)];
  [_inOutBar setAutoresizingMask: NSViewWidthSizable];
  [_rootView addSubview: _inOutBar];
  [_inOutBar release];

/* Set In / Set Out are push-on/push-off buttons so "point is set" shows
   * as a highlighted (blue) pressed state; owner code drives state via
   * setState:. */
  _setInButton = [self transportButtonWithTitle: _(@"Set In")
                                         action: @selector(setInPointAction:)
                                        toolTip: _(@"In point: the part that goes into the film begins at this picture. Click again to take it back.")
                                          width: kRangeButtonWidth];
  [_setInButton setButtonType: NSPushOnPushOffButton];
  _setOutButton = [self transportButtonWithTitle: _(@"Set Out")
                                          action: @selector(setOutPointAction:)
                                         toolTip: _(@"Out point: the part that goes into the film ends at this picture. Click again to take it back.")
                                           width: kRangeButtonWidth + 6];
  [_setOutButton setButtonType: NSPushOnPushOffButton];
  NSButton *addToTimelineButton =
    [self transportButtonWithTitle: _(@"Add")
                            action: @selector(addAssetToTimelineAction:)
                           toolTip: _(@"Add the media, from its in point to its out point, at the cut nearest to the playhead (Return in the library)")
                             width: 48];
  _addToTimelineButton = addToTimelineButton;
  _rangeField = [self nonEditableLabelWithFrame: NSZeroRect];
  _rangeField.stringValue = @"";
  [[_rangeField cell] setLineBreakMode: NSLineBreakByTruncatingTail];

  NSArray *rangeControls = @[ _setInButton, _setOutButton,
                              _addToTimelineButton, _rangeField ];
  for (NSView *control in rangeControls)
    {
      [_inOutBar addSubview: control];
      [control release];
    }

  [self relayoutTransportBarForWidth: NSWidth([_transportBar bounds])];
  [self relayoutRangeBarForWidth: NSWidth([_inOutBar bounds])];
  for (NSView *bar in @[ _transportBar, _inOutBar ])
    {
      [bar setPostsFrameChangedNotifications: YES];
      [[NSNotificationCenter defaultCenter]
        addObserver: self
           selector: @selector(barDidResize:)
               name: NSViewFrameDidChangeNotification
             object: bar];
    }
  [self showRangeControls: NO];
  [self relayoutStage];
  [self updateControlStates];
}

static void PlaceAt(NSView *view, CGFloat x)
{
  [view setFrameOrigin: NSMakePoint(floor(x), NSMinY([view frame]))];
}

/* The timecode on the left, the buttons in the middle under the picture, the
 * volume and Full Screen on the right. What has no room beside the buttons is
 * left out, the volume first, then the timecode. */
- (void)relayoutTransportBarForWidth:(CGFloat)width
{
  NSArray<NSButton *> *buttons = @[ _beginButton, _backButton, _playButton,
                                    _forwardButton, _endButton ];
  CGFloat buttonsWidth = ([buttons count] - 1) * kTransportGap;
  for (NSButton *button in buttons)
    buttonsWidth += NSWidth([button frame]);

  CGFloat timeWidth = NSWidth([_timeField frame]) + kControlGap;
  CGFloat volumeWidth = kSpeakerSide + kTransportGap
                        + NSWidth([_volumeSlider frame]) + kControlGap;
  CGFloat left = kEdgePadding;
  CGFloat right = width - kEdgePadding - NSWidth([_fullscreenButton frame]);
  PlaceAt(_fullscreenButton, right);
  right -= kControlGap;

  CGFloat room = right - left - buttonsWidth;
  BOOL showVolume = room >= timeWidth + volumeWidth;
  BOOL showTime = room >= timeWidth;
  [_volumeSlider setHidden: !showVolume];
  [_speakerView setHidden: !showVolume];
  [_timeField setHidden: !showTime];
  if (showTime)
    {
      PlaceAt(_timeField, left);
      left += timeWidth;
    }
  if (showVolume)
    {
      right -= volumeWidth;
      PlaceAt(_speakerView, right + kControlGap);
      PlaceAt(_volumeSlider, right + kControlGap + kSpeakerSide + kTransportGap);
    }

  CGFloat x = MAX(left, MIN(right - buttonsWidth, (width - buttonsWidth) / 2));
  for (NSButton *button in buttons)
    {
      PlaceAt(button, x);
      x += NSWidth([button frame]) + kTransportGap;
    }
}

/* Set In / Set Out on the left, Add on the right, label stretching in
 * between. */
- (void)relayoutRangeBarForWidth:(CGFloat)width
{
  CGFloat x = kEdgePadding;
  NSRect frame = _setInButton.frame;
  frame.origin.x = x;
  _setInButton.frame = frame;
  x += frame.size.width + kControlGap;

  frame = _setOutButton.frame;
  frame.origin.x = x;
  _setOutButton.frame = frame;

  CGFloat right = width - kEdgePadding;
  frame = _addToTimelineButton.frame;
  frame.origin.x = right - frame.size.width;
  _addToTimelineButton.frame = frame;

  CGFloat labelX = _setOutButton.frame.origin.x
                   + _setOutButton.frame.size.width + kControlGap;
  CGFloat labelW = _addToTimelineButton.frame.origin.x - kControlGap - labelX;
  if ([_setInButton isHidden])
    {
      labelX = kEdgePadding;
      labelW = width - 2 * kEdgePadding;
    }
  _rangeField.frame = NSMakeRect(labelX, 5, MAX(labelW, 40.0), 18);
}

- (void)showRangeControls:(BOOL)shows
{
  for (NSView *control in @[ _setInButton, _setOutButton,
                             _addToTimelineButton ])
    {
      [control setHidden: !shows];
    }
  [self relayoutRangeBarForWidth: NSWidth([_inOutBar bounds])];
  [self updateRangeDisplay];
}

/* The bars are laid out again at every width: autoresizing alone slid the
 * right cluster over the play buttons in a narrow viewer. Each bar from
 * its own width, since the other one may not have been resized yet. */
- (void)barDidResize:(NSNotification *)notification
{
  NSView *bar = [notification object];
  if (bar == _transportBar)
    [self relayoutTransportBarForWidth: NSWidth([bar bounds])];
  else
    [self relayoutRangeBarForWidth: NSWidth([bar bounds])];
}

/* Stacking from the bottom: transport, what is shown with its in and out
 * point, seek directly under the video, and above it what is wrong. */
- (void)relayoutStage
{
  CGFloat barsHeight = 3 * kBarHeight;

  if (_fullscreenBar == nil)
    [_seekBar setFrame: NSMakeRect(0, 2 * kBarHeight,
                                   NSWidth(_rootView.bounds), kBarHeight)];

  NSRect rootBounds = _rootView.bounds;
  NSRect stageFrame = NSMakeRect(0, barsHeight,
                                 rootBounds.size.width,
                                 rootBounds.size.height - barsHeight);
  if (![_problemField isHidden])
    {
      stageFrame.size.height -= kProblemHeight;
      [_problemField setFrame:
        NSMakeRect(kEdgePadding, NSMaxY(rootBounds) - kProblemHeight,
                   rootBounds.size.width - 2 * kEdgePadding, kProblemHeight)];
    }
  if (stageFrame.size.height < 40)
    stageFrame.size.height = 40;
  [_stageView setFrame: stageFrame];
  /* In full screen the picture is in a window of its own. */
  if (_fullscreenWindow == nil)
    [_frameView setFrame: [_stageView bounds]];
  /* Nobody else paints what the stage and the bars leave free now. */
  [_rootView setNeedsDisplay: YES];
}

#pragma mark - What is wrong

/* The engine says in plain words why it cannot show the film or play its
 * sound. It is asked after every picture, so the line goes away as soon as
 * an edit has repaired the film. */
- (void)updateProblem
{
  NSString *problem = nil;
  if ([(id)_engine isKindOfClass: [VEMLTEngine class]])
    {
      VEMLTEngine *engine = (VEMLTEngine *)_engine;
      NSError *error = engine.graphError ?: engine.soundError;
      problem = [error localizedDescription];
    }
  if ([problem ?: @"" isEqualToString: [_problemField stringValue]])
    return;
  [_problemField setStringValue: problem ?: @""];
  [_problemField setToolTip: problem];
  [_problemField setHidden: problem == nil];
  [self relayoutStage];
}

#pragma mark - Playback

- (BOOL)isPlaying
{
  return _playTimer != nil;
}

- (void)showPlayButtonFor:(BOOL)playing
{
  [_playButton setTitle: playing ? _(@"Pause") : _(@"Play")];
  [_playButton setImage: [VEIcon buttonIconNamed:
                            playing ? @"viewer-pause" : @"viewer-play"]];
}

- (void)pausePlayback
{
  /* Stepping and seeking pause too; only a real stop is announced. */
  BOOL wasPlaying = (_playTimer != nil);
  if (_playTimer)
    {
      [_playTimer invalidate];
      [_playTimer release];
      _playTimer = nil;
    }
  [_engine stopAudioPlayback];
  [_playbackStartWall release];
  _playbackStartWall = nil;
  [self showPlayButtonFor: NO];
  if (_previewScale < 1.0)
    {
      /* A picture that stands still is looked at closely. */
      _previewScale = 1.0;
      if ([_rootView window] != nil)
        [self renderAtPosition: _position];
    }
  if (wasPlaying)
    [[NSNotificationCenter defaultCenter]
      postNotificationName: VEViewerPlaybackStateDidChangeNotification
                    object: self];
}

- (void)startPlayback
{
  [self startPlaybackInDirection: 1];
}

- (void)startPlaybackInDirection:(NSInteger)direction
{
  if (_playTimer || _duration <= 0.0)
    return;
  _playDirection = direction;
  if (direction > 0 && _position >= _outPoint)
    _position = _inPoint;
  [self ensureEngine];

  /* The first time this opens the files. The film begins after it, or its
   * first pictures would be left out and its sound come late. A failure (no
   * audio device, e.g. in a headless test) leaves the picture playing
   * silently rather than stopping playback altogether. */
  [_engine setPlaybackVolume: _muted ? 0.0 : _volume];
  if (direction > 0)
    [_engine startAudioPlaybackAtTime: _position];
  _playbackStartPosition = _position;
  [_playbackStartWall release];
  _playbackStartWall = [[NSDate alloc] init];
  [self updateProblem];

  [self showPlayButtonFor: YES];
  _playedFrame = -1;
  _playedFollowers = 0.0;
  _previewScale = 1.0;
  _frameSeconds = 0.0;
  _framesTimed = 0;
  _fullerSeconds = 0.0;
  _previewScaleSettled = NO;
  /* Twice as often as there are frames, so that none is missed because the
   * timer and the film are out of step. */
  _playTimer = [[NSTimer timerWithTimeInterval: 0.5 / [_engine frameRate]
					target: self
				      selector: @selector(playTick:)
				      userInfo: nil
				       repeats: YES] retain];
  [[NSRunLoop mainRunLoop] addTimer: _playTimer
			    forMode: NSDefaultRunLoopMode];
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VEViewerPlaybackStateDidChangeNotification
                  object: self];
}

- (void)playTick:(NSTimer *)timer
{
  (void)timer;
  NSTimeInterval elapsed = [[NSDate date] timeIntervalSinceDate: _playbackStartWall];
  double newPos = _playbackStartPosition + _playDirection * elapsed;
  double end = _playDirection > 0 ? _outPoint : 0.0;
  if (_playDirection > 0 ? newPos >= end : newPos <= end)
    {
      newPos = end;
      [self pausePlayback];
    }
  _position = newPos;
  long frame = (long)floor(newPos * [_engine frameRate] + 0.001);
  if (frame == _playedFrame && [self isPlaying])
    return;
  _playedFrame = frame;

  NSTimeInterval began = [NSDate timeIntervalSinceReferenceDate];
  [self showPictureAtPosition: _position];
  [_frameView displayIfNeeded];
  NSTimeInterval ended = [NSDate timeIntervalSinceReferenceDate];
  [self adaptPreviewToFrameTime: ended - began];

  /* The clock, the spectrum and the playhead follow ten times a second:
   * drawing the timeline costs as much as a picture. */
  if ([self isPlaying] && ended - _playedFollowers < 0.1)
    return;
  _playedFollowers = ended;
  [_frameView updateFrequencyBands:
    [_engine audioFrequencyBandsAtTime: _position]];
  [self updateTransportRange];

  [self tellPosition];
}

/* The playhead of the timeline goes along. Media from the library has a time
 * of its own, which says nothing about the film. */
- (void)tellPosition
{
  if (!_sourceMode
      && [_delegate respondsToSelector: @selector(viewerDidChangePosition:)])
    [_delegate viewerDidChangePosition: _position];
}

/* Makes the preview coarser when frames take longer than they last, a step
 * at a time, and takes back a step that was no use, as when it is reading
 * the file that takes the time. */
- (void)adaptPreviewToFrameTime:(double)seconds
{
  if (![self isPlaying] || _previewScaleSettled)
    return;
  _frameSeconds += seconds;
  if (++_framesTimed < 6)
    return;
  double average = _frameSeconds / _framesTimed;
  _frameSeconds = 0.0;
  _framesTimed = 0;

  if (_fullerSeconds > 0.0 && average > 0.85 * _fullerSeconds)
    {
      _previewScale = MIN(1.0, _previewScale + 0.25);
      _previewScaleSettled = YES;
      return;
    }
  _fullerSeconds = 0.0;
  if (average > 0.8 / [_engine frameRate] && _previewScale > 0.25)
    {
      _fullerSeconds = average;
      _previewScale -= 0.25;
    }
}

- (void)setPosition:(double)position
{
  _position = MAX(0.0, MIN(position, _duration));
  [self updateTransportRange];
  [self renderAtPosition: _position];
  [self tellPosition];
}

- (void)ensureEngine
{
  if (_engine)
    return;
  /* Own engine by default; setEngine: replaces it when a shared graph is
   * wanted (document-driven timeline playback). */
  _engine = [[VEMLTEngine alloc] init];
}

- (void)renderAtPosition:(double)seconds
{
  [self showPictureAtPosition: seconds];
  NSArray<NSNumber *> *bands = [_engine audioFrequencyBandsAtTime: seconds];
  [_frameView updateFrequencyBands: bands];
}

- (void)showPictureAtPosition:(double)seconds
{
  [self ensureEngine];
  [self showPictureOf: _engine atTime: seconds];
  [self updateProblem];
}

- (void)showPictureOf:(id <VEMediaEngine>)engine atTime:(double)seconds
{
  NSRect bounds = _frameView.bounds;
  /* Cap the pull resolution so previews stay cheap even when the pane is
   * huge (SPEC 25: reduced preview quality beats a stalled UI). */
  CGFloat w = MIN(bounds.size.width, 960);
  CGFloat h = MIN(bounds.size.height, 540);
  if (w < 160 || h < 90)
    {
      w = 320;
      h = 180;
    }
  [engine setPreviewSize: NSMakeSize(floor(w * _previewScale),
                                     floor(h * _previewScale))];
  [_frameView setFrameImage: [engine renderFrameAtTime: seconds]];
}

#pragma mark - Another picture for a moment

- (void)showForNow:(VEProject *)project atTime:(double)seconds
{
  [self pausePlayback];
  if (project != _momentProject)
    {
      [_momentProject release];
      _momentProject = [project retain];
      [_momentEngine release];
      _momentEngine = nil;
    }
  _momentTime = seconds;
  _showsMoment = YES;
  [self updateHint];
  [self showMomentSoon];
}

/* One picture when the pointer rests or the events are worked off, not one for
 * every event. */
- (void)showMomentSoon
{
  if (_momentIsDue)
    return;
  _momentIsDue = YES;
  [self performSelector: @selector(showMoment) withObject: nil afterDelay: 0.0];
}

- (void)showMoment
{
  _momentIsDue = NO;
  if (_momentProject == nil)
    {
      [self showPictureAtPosition: _momentTime];
      return;
    }
  if (_momentEngine == nil)
    {
      VEMLTEngine *engine = [[VEMLTEngine alloc] init];
      NSError *error = nil;
      if (![engine synchronizeWithProject: _momentProject error: &error])
        {
          NSLog(@"ViewerController: no picture of the clip (%@)",
                [error localizedDescription]);
          [engine release];
          return;
        }
      _momentEngine = engine;
    }
  [self showPictureOf: _momentEngine atTime: _momentTime];
}

- (void)forgetMoment
{
  [NSObject cancelPreviousPerformRequestsWithTarget: self
                                           selector: @selector(showMoment)
                                             object: nil];
  _momentIsDue = NO;
  _showsMoment = NO;
  [_momentProject release];
  _momentProject = nil;
  [_momentEngine release];
  _momentEngine = nil;
}

- (void)showAgain
{
  if (!_showsMoment)
    return;
  [self forgetMoment];
  [self updateHint];
  [self showPictureAtPosition: _position];
}

#pragma mark - Transport actions

- (void)gotoBeginning:(id)sender
{
  (void)sender;
  [self pausePlayback];
  [self setPosition: 0.0];
}

- (void)stepBackward:(id)sender
{
  (void)sender;
  [self pausePlayback];
  [self setPosition: _position - 1.0 / [_engine frameRate]];
}

- (void)togglePlayPause:(id)sender
{
  (void)sender;
  if ([self isPlaying])
    [self pausePlayback];
  else
    [self startPlayback];
}

- (void)shuttle:(NSInteger)direction
{
  if ([self isPlaying] && direction == _playDirection)
    return;
  [self pausePlayback];
  if (direction != 0)
    [self startPlaybackInDirection: direction];
}

- (void)stepForward:(id)sender
{
  (void)sender;
  [self pausePlayback];
  [self setPosition: _position + 1.0 / [_engine frameRate]];
}

- (void)gotoEnd:(id)sender
{
  (void)sender;
  [self pausePlayback];
  [self setPosition: _duration];
}

- (void)seekChanged:(id)sender
{
  (void)sender;
  double position = [self frameNearest: [_seekBar doubleValue]];
  if ([self isPlaying])
    {
      /* Restart the clock from the new spot instead of fighting the drag. */
      [self pausePlayback];
      [self setPosition: position];
      [self startPlayback];
    }
  else
    {
      [self setPosition: position];
    }
}

- (void)volumeChanged:(id)sender
{
  _volume = [(NSSlider *) sender doubleValue];
  [_engine setPlaybackVolume: _muted ? 0.0 : _volume];
}

- (void)setMuted:(BOOL)muted
{
  _muted = muted;
  [_engine setPlaybackVolume: _muted ? 0.0 : _volume];
}

#pragma mark - Range actions

/* The picture that is shown lasts one frame; a mark or a seek between two
 * frames would cut where nothing begins. */
- (double)frameNearest:(double)time
{
  double fps = [_engine frameRate];
  return round(time * fps) / fps;
}

- (void)setInPointAction:(id)sender
{
  (void)sender;
  if (!_sourceMode)
    return;
  /* Pressed again at the same place it takes the mark away, elsewhere it
   * moves it. A set flag (not the value) tracks this, so position 0
   * remains a valid in point. */
  double mark = MIN([self frameNearest: _position], _outPoint);
  if (_inPointSet && fabs(mark - _inPoint) < 0.001)
    {
      _inPointSet = NO;
      _inPoint = 0.0;
    }
  else
    {
      _inPointSet = YES;
      _inPoint = mark;
    }
  [self rememberMarkedRange];
  [self updateRangeDisplay];
  [self updateInOutButtons];
  [self notifyRangeChanged];
}

- (void)setOutPointAction:(id)sender
{
  (void)sender;
  if (!_sourceMode)
    return;
  double mark = MAX([self frameNearest: _position], _inPoint);
  if (_outPointSet && fabs(mark - _outPoint) < 0.001)
    {
      _outPointSet = NO;
      _outPoint = _duration;
    }
  else
    {
      _outPointSet = YES;
      _outPoint = MIN(mark, _duration);
    }
  [self rememberMarkedRange];
  [self updateRangeDisplay];
  [self updateInOutButtons];
  [self notifyRangeChanged];
}

/* Button highlight follows the explicit set flags, NOT the values - a set
 * flag is the only way to distinguish "in at 0" and "out at clip end"
 * from "never set". */
- (void)updateInOutButtons
{
  BOOL hasContent = _sourceMode && _duration > 0.0;
  [_setInButton setState: (hasContent && _inPointSet) ? NSOnState : NSOffState];
  [_setOutButton setState: (hasContent && _outPointSet) ? NSOnState : NSOffState];
}

- (void)notifyRangeChanged
{
  if (_delegate && [_delegate respondsToSelector: @selector(viewerDidChangeRange:)])
    [_delegate viewerDidChangeRange: self];
}

- (void)addAssetToTimelineAction:(id)sender
{
  (void)sender;
  if (_delegate && [_delegate respondsToSelector: @selector(viewerDidRequestAddToTimeline:)])
    [_delegate viewerDidRequestAddToTimeline: self];
}

- (void)frameView:(VEViewerFrameView *)view didAcceptDrop:(VEMediaDrop *)drop
{
  (void)view;
  if ([_delegate respondsToSelector: @selector(viewer:didAcceptDrop:)])
    [_delegate viewer: self didAcceptDrop: drop];
}

- (NSMenu *)menuForPicture
{
  return [_delegate respondsToSelector: @selector(menuForPictureInViewer:)]
    ? [_delegate menuForPictureInViewer: self] : nil;
}

- (void)updateRangeDisplay
{
  if (!_sourceMode)
    {
      [_rangeField setStringValue: _(@"Film")];
      return;
    }
  /* The name comes last: it is what a narrow viewer can cut off. */
  NSString *text =
    [NSString stringWithFormat: _(@"In %1$@ / Out %2$@ - %3$@"),
              VEFormatClock(_inPoint, [_engine frameRate]),
              VEFormatClock(_outPoint, [_engine frameRate]),
              _currentAsset.name];
  [_rangeField setStringValue: text];
}

#pragma mark - Fullscreen

- (void)toggleFullscreen:(id)sender
{
  (void)sender;
  if (_fullscreenWindow)
    [self exitFullscreen];
  else
    [self enterFullscreen];
}

- (void)enterFullscreen
{
  if (_fullscreenWindow)
    return;

  NSRect screenFrame = [[NSScreen mainScreen] frame];

  [_frameView retain];          // keep alive across the superview swap
  [_frameView removeFromSuperview];

  VEBorderlessWindow *window =
    [[VEBorderlessWindow alloc] initWithContentRect: screenFrame
					  styleMask: NSBorderlessWindowMask
					    backing: NSBackingStoreBuffered
					      defer: NO];
  NSView *content = [window contentView];
  [content addSubview: _frameView];
  [_frameView setFrame: [content bounds]];
  [_frameView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [_frameView release];         // window now owns it

  /* Above the menu bar, which belongs to another application. */
  [window setLevel: NSMainMenuWindowLevel + 1];
  window.viewer = self;
  [window setAcceptsMouseMovedEvents: YES];

  _fullscreenWindow = window;   // our ivar keeps the window itself
  [self moveControlsIntoFullscreen];
  [window makeKeyAndOrderFront: self];
  [window makeFirstResponder: _frameView];

  _fullscreenButton.title = _(@"Exit Full Screen");
  [_fullscreenButton setToolTip: _(@"Exit Full Screen (Escape)")];
  [self showFullscreenBar];
}

/* The seek bar and the transport row come along in a bar over the picture. */
- (void)moveControlsIntoFullscreen
{
  NSView *content = [_fullscreenWindow contentView];
  CGFloat width = MIN(kFullscreenBarWidth, NSWidth([content bounds]));
  NSTextField *hint = [[self nonEditableLabelWithFrame:
    NSMakeRect(kEdgePadding, 4, width - 2 * kEdgePadding, 16)] autorelease];
  CGFloat hintHeight = 20.0;

  _fullscreenBar = [[VEFullscreenBar alloc] initWithFrame:
    NSMakeRect(floor((NSWidth([content bounds]) - width) / 2), 2 * kBarHeight,
               width, 2 * kBarHeight + hintHeight)];
  [hint setStringValue: _(@"Press Escape to leave full screen")];
  [_fullscreenBar addSubview: hint];
  for (NSView *row in @[ _transportBar, _seekBar ])
    {
      [row retain];
      [row removeFromSuperview];
      [_fullscreenBar addSubview: row];
      [row release];
    }
  [_transportBar setFrame: NSMakeRect(0, hintHeight, width, kBarHeight)];
  [_seekBar setFrame: NSMakeRect(kEdgePadding, hintHeight + kBarHeight,
                                 width - 2 * kEdgePadding, kBarHeight)];
  [content addSubview: _fullscreenBar];
  [_fullscreenBar release];     // the window owns it
}

- (void)moveControlsBack
{
  for (NSView *row in @[ _transportBar, _seekBar ])
    {
      [row retain];
      [row removeFromSuperview];
      [_rootView addSubview: row];
      [row release];
    }
  [_fullscreenBar removeFromSuperview];
  _fullscreenBar = nil;
  [_transportBar setFrame:
    NSMakeRect(0, 0, NSWidth([_rootView bounds]), kBarHeight)];
}

- (void)showFullscreenBar
{
  [_fullscreenBar setHidden: NO];
  [NSObject cancelPreviousPerformRequestsWithTarget: self
                                           selector: @selector(hideFullscreenBar)
                                             object: nil];
  [self performSelector: @selector(hideFullscreenBar)
             withObject: nil
             afterDelay: kFullscreenBarSeconds];
}

- (void)hideFullscreenBar
{
  /* What is pointed at stays. */
  NSPoint pointer = [_fullscreenBar convertPoint:
    [_fullscreenWindow mouseLocationOutsideOfEventStream] fromView: nil];
  if (NSPointInRect(pointer, [_fullscreenBar bounds]))
    {
      [self showFullscreenBar];
      return;
    }
  [_fullscreenBar setHidden: YES];
  [NSCursor setHiddenUntilMouseMoves: YES];
}

- (void)exitFullscreen
{
  if (!_fullscreenWindow)
    return;

  [NSObject cancelPreviousPerformRequestsWithTarget: self
                                           selector: @selector(hideFullscreenBar)
                                             object: nil];
  [self moveControlsBack];
  [_frameView retain];
  [_frameView removeFromSuperview];     // detaches from borderless window
  [_stageView addSubview: _frameView];
  [_frameView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [_frameView setFrame: [_stageView bounds]];
  [_frameView release];         // balance the enter-side claim

  /* Escape comes from the window itself, which is still handling the key:
   * it has to live until that is over. */
  [_fullscreenWindow setReleasedWhenClosed: NO];
  [_fullscreenWindow close];
  [_fullscreenWindow autorelease];
  _fullscreenWindow = nil;
  [self relayoutStage];

  _fullscreenButton.title = _(@"Full Screen");
  [_fullscreenButton setToolTip: _(@"Full Screen (⇧⌘F)")];
  [self renderAtPosition: _position];
}

#pragma mark - State display

- (void)updateTransportRange
{
  NSString *clock =
    [NSString stringWithFormat: @"%@ / %@",
              VEFormatClock(_position, [_engine frameRate]),
              VEFormatClock(_duration, [_engine frameRate])];
  [_timeField setAttributedStringValue:
    [VELook timecode: clock font: [_timeField font]]];

  [_seekBar setMaxValue: _duration];
  [_seekBar setDoubleValue: _position];

  if (_sourceMode)
    [self updateRangeDisplay];
}

- (void)updateControlStates
{
  BOOL hasContent = _duration > 0.0;
  [_beginButton setEnabled: hasContent];
  [_backButton setEnabled: hasContent];
  [_playButton setEnabled: hasContent];
  [_forwardButton setEnabled: hasContent];
  [_endButton setEnabled: hasContent];
  [_seekBar setEnabled: hasContent];
  [_setInButton setEnabled: hasContent];
  [_setOutButton setEnabled: hasContent];
  [self updateHint];
}

/* A new film is black; what to do with it stands in its place. */
- (void)updateHint
{
  _frameView.hint = _sourceMode || _duration > 0.0 || _showsMoment ? nil :
    _(@"The film is empty. Drag media into the timeline to begin.");
}

#pragma mark - Safe Areas

- (VEViewerFrameView *)frameView
{
  return _frameView;
}

- (VESafeAreaMode)safeAreaMode
{
  return [_frameView safeAreaMode];
}

- (void)setSafeAreaMode:(VESafeAreaMode)mode
{
  [_frameView setSafeAreaMode: mode];
}

@end
