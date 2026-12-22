/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "InspectorController.h"
#import "VEMenuChoices.h"
#import "VETimecode.h"

#import "VideoDocument.h"
#import "VEProject.h"
#import "VEClip.h"
#import "VEEffect.h"
#import "VEEffectCatalog.h"
#import "VEDuckingEffect.h"
#import "VEDuckingCommand.h"
#import "VEMediaAsset.h"
#import "VECommandStack.h"
#import "VEClipStateCommand.h"
#import "VEEditingCommands.h"
#import "VEMLTEngine.h"
#import "VEMediaEngine.h"
#import "ViewerController.h"
#import "VEAutoMotionPreset.h"
#import "VEKeyframeAnimation.h"
#import "VEThumbnailCache.h"
#import "VEAudioEffect.h"
#import "VEWaveformCache.h"
#import "VEImportQueue.h"
#import "VESpeedKeyframe.h"
#import "TimelineController.h"

/* Wide enough for margin, label, slider, keyframe button and value field
 * side by side, so neither the button nor the field gets cut off. */
static const CGFloat kInspectorWidth = 294.0;
static const CGFloat kRowHeight = 22.0;
static const CGFloat kLabelWidth = 80.0;
static const CGFloat kSliderWidth = 120.0;
static const CGFloat kKeyframeButtonWidth = 20.0;
static const CGFloat kFieldWidth = 50.0;
static const CGFloat kControlGap = 4.0;
static const CGFloat kMargin = 8.0;
static const CGFloat kGroupSpacing = 12.0;

@interface InspectorController () <NSTextViewDelegate>
- (void)buildInterface;
- (void)holdClip:(VEClip *)clip clips:(NSArray<VEClip *> *)clips;
- (void)rebuildContent;
- (void)forgetRowControls;
- (void)showClipProperties;
- (void)fitContentToRows;
- (CGFloat)addGroupHeader:(NSString *)title atY:(CGFloat)y;
- (NSTextField *)makeLabeledField:(NSString *)label frame:(NSRect)frame;
- (NSSlider *)makeSliderAtY:(CGFloat)y getter:(SEL)getter setter:(SEL)setter;
- (NSTextField *)makeValueFieldRightOf:(NSSlider *)slider atY:(CGFloat)y width:(CGFloat)width;
- (void)addRowLabel:(NSString *)label atY:(CGFloat)y;
- (CGFloat)rowWidth;
- (CGFloat)sliderWidth;
- (void)widenLabelColumn;
- (void)showValue:(double)value inField:(NSTextField *)field;
- (void)titleTextChanged:(id)sender;
- (void)transitionChanged:(id)sender;
- (void)transitionDurationChanged:(id)sender;
- (void)autoMotionChanged:(id)sender;
- (void)duckingChanged:(id)sender;
- (BOOL)clipIsImageClip:(VEClip *)clip;
- (void)keyframeButtonClicked:(id)sender;
- (void)defaultImageDurationChanged:(id)sender;
- (void)colorLabelChanged:(id)sender;
@end

@implementation InspectorController

/* Timecode needs the project's frame rate; without a project the plain
 * seconds still have to show up somewhere sensible. */
- (double)projectFPS
{
  double fps = _document.project.settings.fps;
  return fps > 0.0 ? fps : 25.0;
}

@synthesize document = _document;

/* Nothing else asks for the project settings before the first clip
 * selection, so they show as soon as the inspector has its document. */
- (void)setDocument:(VideoDocument *)document
{
  _document = document;
  if (document == nil)
    {
      /* The project is going away and takes its clips along. */
      [self holdClip: nil clips: nil];
      return;
    }
  [self rebuildContent];
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      [self buildInterface];
    }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [self holdClip: nil clips: nil];
  [_panel release];
  [_contentView release];
  [super dealloc];
}

/* The clips shown are owned: the timeline hands over a list nobody else
 * keeps, and an undo can take a clip out of the project before the
 * selection follows. */
- (void)holdClip:(VEClip *)clip clips:(NSArray<VEClip *> *)clips
{
  [clip retain];
  [_currentClip release];
  _currentClip = clip;
  NSArray *copy = [clips copy];
  [_selectedClips release];
  _selectedClips = copy;
  _currentEffect = nil;
}

- (BOOL)clipIsOnOverlayTrack:(VEClip *)clip
{
  if (_document == nil || _document.project == nil)
    return NO;
  VETimeline *timeline = _document.project.timeline;
  for (VETrack *track in timeline.tracks)
    {
      if (track.kind == VETrackKindOverlay
          && [track.clips containsObject: clip])
        return YES;
    }
  return NO;
}

- (NSView *)panel
{
  return _panel;
}

#pragma mark - Public API

- (void)showForClip:(VEClip *)clip
{
  [self holdClip: clip clips: nil];
  [self rebuildContent];
}

- (void)showForEffect:(VEEffect *)effect onClip:(VEClip *)clip
{
  [self holdClip: clip clips: nil];
  _currentEffect = effect;
  [self rebuildContent];
}

- (void)showForTransitionOnClip:(VEClip *)clip edge:(NSInteger)edge
{
  (void)edge;
  [self holdClip: clip clips: nil];
  [self rebuildContent];
}

- (void)clearSelection
{
  [self holdClip: nil clips: nil];
  [self rebuildContent];
}

- (void)showForClips:(NSArray<VEClip *> *)clips
{
  [self holdClip: nil clips: clips];
  [self rebuildContent];
}

#pragma mark - Interface building

- (void)buildInterface
{
  /* A video clip shows far more rows than fit in the window, so the rows
   * scroll instead of being cut off; the scroller gets its own strip so it
   * never covers the right edge of the rows. */
  NSSize panelSize =
    [NSScrollView frameSizeForContentSize: NSMakeSize(kInspectorWidth, 400)
                    hasHorizontalScroller: NO
                      hasVerticalScroller: YES
                               borderType: NSNoBorder];
  _panel = [[NSScrollView alloc] initWithFrame:
    NSMakeRect(0, 0, panelSize.width, panelSize.height)];
  [_panel setHasVerticalScroller: YES];
  [_panel setHasHorizontalScroller: NO];
  [_panel setBackgroundColor: [NSColor windowBackgroundColor]];
  /* The split view gives the pane less width than requested (its dividers
   * take a share), so the scroll view follows the pane's width; otherwise
   * the scroller would stick out of the pane and be cut off. */
  [_panel setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];

  _contentView = [[NSView alloc] initWithFrame:
    NSMakeRect(0, 0, kInspectorWidth, [_panel contentSize].height)];
  [_panel setDocumentView: _contentView];

  NSClipView *clipView = [_panel contentView];
  [clipView setPostsFrameChangedNotifications: YES];
  [[NSNotificationCenter defaultCenter]
    addObserver: self
       selector: @selector(visibleAreaDidResize:)
           name: NSViewFrameDidChangeNotification
         object: clipView];
}

- (void)visibleAreaDidResize:(NSNotification *)notification
{
  (void)notification;
  [self fitContentToRows];
}

/* The builders stack rows downwards from the top of the document view as
 * it currently is, so the last rows can end up below y = 0. Sizing the
 * document view to the rows and moving them up by the overflow keeps the
 * first row at the top edge and makes every row reachable by scrolling. */
- (void)fitContentToRows
{
  NSClipView *clipView = [_panel contentView];
  CGFloat visibleHeight = NSHeight([clipView bounds]);
  NSRect oldFrame = [_contentView frame];
  /* Keeps the row the user was looking at in place across a rebuild. */
  CGFloat scrolledFromTop = NSHeight(oldFrame) - NSMaxY([clipView bounds]);

  NSArray *rows = [_contentView subviews];
  CGFloat lowest = 0.0;
  CGFloat highest = 0.0;
  if ([rows count] > 0)
    {
      lowest = CGFLOAT_MAX;
      highest = -CGFLOAT_MAX;
      for (NSView *row in rows)
        {
          lowest = MIN(lowest, NSMinY([row frame]));
          highest = MAX(highest, NSMaxY([row frame]));
        }
    }

  CGFloat height = MAX(visibleHeight, highest - lowest + 2 * kMargin);
  CGFloat shift = height - kMargin - highest;
  for (NSView *row in rows)
    {
      NSRect frame = [row frame];
      [row setFrameOrigin: NSMakePoint(NSMinX(frame), NSMinY(frame) + shift)];
    }
  /* As wide as what is visible, never wider: under a fractional scale
   * factor the clip view is narrower than kInspectorWidth by a fraction,
   * and a document that sticks out under the scroller leaves a seam there
   * that every redisplay blends again. */
  [_contentView setFrameSize: NSMakeSize(NSWidth([clipView bounds]), height)];

  CGFloat y = MAX(0.0, MIN(height - visibleHeight,
                           height - visibleHeight - scrolledFromTop));
  [clipView scrollToPoint: NSMakePoint(0.0, y)];
  [_panel reflectScrolledClipView: clipView];
  [_contentView setNeedsDisplay: YES];
}

/* The rows belong to the content view; these are only references to the
 * current ones, which go away with the rows below. */
- (void)forgetRowControls
{
  _titleField = nil;
  _startField = nil;
  _durationField = nil;
  _replaceMediaButton = nil;
  _volumeSlider = nil;
  _volumeField = nil;
  _volumeKeyframeButton = nil;
  _volumeKeyframeTrack = nil;
  _speedSlider = nil;
  _speedField = nil;
  _speedPresetPopup = nil;
  _keyframeStylePopup = nil;
  _reverseCheckbox = nil;
  _opacitySlider = nil;
  _opacityField = nil;
  _opacityKeyframeButton = nil;
  _opacityKeyframeTrack = nil;
  _fadeInSlider = nil;
  _fadeInField = nil;
  _fadeOutSlider = nil;
  _fadeOutField = nil;
  _opacityFadeInSlider = nil;
  _opacityFadeInField = nil;
  _opacityFadeOutSlider = nil;
  _opacityFadeOutField = nil;
  _audioGainSlider = nil;
  _audioGainField = nil;
  _brightnessSlider = nil;
  _contrastSlider = nil;
  _saturationSlider = nil;
  _blurSlider = nil;
  _cropLeftSlider = nil;
  _cropRightSlider = nil;
  _cropTopSlider = nil;
  _cropBottomSlider = nil;
  _titleTextField = nil;
  _titleFontField = nil;
  _titleSizeField = nil;
  _titleColorField = nil;
  _titleBgColorField = nil;
  _transitionInPopup = nil;
  _transitionOutPopup = nil;
  _transitionInDurationField = nil;
  _transitionOutDurationField = nil;
  _duckingCheckbox = nil;
  _duckingAmountSlider = nil;
  _duckingAmountField = nil;
  _duckingTransitionSlider = nil;
  _duckingTransitionField = nil;
  _stabilizationCheckbox = nil;
  _addAudioEffectButton = nil;
  _audioEffectTypePopup = nil;
  _positionXSlider = nil;
  _positionXField = nil;
  _positionYSlider = nil;
  _scaleSlider = nil;
  _rotationSlider = nil;
  _scaleField = nil;
  _rotationField = nil;
  _proxyModePopup = nil;
  _positionYField = nil;
  _flipHorizontalButton = nil;
  _flipVerticalButton = nil;
  _imageDurationSlider = nil;
  _imageDurationField = nil;
  _authorField = nil;
  _descriptionField = nil;
  _creationDateField = nil;
  _tagsField = nil;
  _notesTextView = nil;
  _colorLabelPopup = nil;
  _speedStatusField = nil;
  _addSpeedKeyframeButton = nil;
  _speedKeyframeListView = nil;
}

- (void)rebuildContent
{
  [self forgetRowControls];
  for (NSView *sub in [_contentView subviews])
    [sub removeFromSuperview];
  [_contentView setFrameSize:
    NSMakeSize(NSWidth([[_panel contentView] bounds]),
               NSHeight([_contentView frame]))];

  if (_currentClip == nil && [_selectedClips count] == 0)
    [self showProjectSettings];
  else if (_currentClip == nil && [_selectedClips count] > 1)
    [self showMultiSelectUI];
  else
    [self showClipProperties];

  [self widenLabelColumn];
  [self fitContentToRows];
}

- (void)showClipProperties
{
  CGFloat y = [_contentView bounds].size.height - kMargin;

  y = [self addGroupHeader: _(@"Clip") atY: y];
  y -= kRowHeight + 4;

  [self addRowLabel: _(@"Start:") atY: y];
  NSRect startFrame = NSMakeRect(kMargin + kLabelWidth, y, [self sliderWidth], kRowHeight);
  _startField = [self makeLabeledField: @"" frame: startFrame];
  /* A clip in the storyline sits where the clips before it end, so only
   * clips beside the storyline can be placed by hand. */
  if (![self clipIsOnMainTrack: _currentClip])
    [self makeFieldEditable: _startField
                     action: @selector(startFieldChanged:)];
  [_contentView addSubview: _startField];

  [_startField release];
  NSString *startStr = [VETimecode stringFromSeconds: _currentClip.timelineStart
                                                 fps: [self projectFPS]];
  [_startField setStringValue: startStr];

  y -= kRowHeight + 4;
  [self addRowLabel: _(@"Duration:") atY: y];
  NSRect durFrame = NSMakeRect(kMargin + kLabelWidth, y, [self sliderWidth], kRowHeight);
  _durationField = [self makeLabeledField: @"" frame: durFrame];
  [self makeFieldEditable: _durationField
                   action: @selector(durationFieldChanged:)];
  [_contentView addSubview: _durationField];
  [_durationField release];
  NSString *durStr = [VETimecode stringFromSeconds: [_currentClip timelineDuration]
                                               fps: [self projectFPS]];
  [_durationField setStringValue: durStr];

  if (!_currentClip.isTitleClip)
    {
      y -= kRowHeight + 4;
      NSRect buttonRect = NSMakeRect(kMargin, y, [self rowWidth], kRowHeight);
      _replaceMediaButton = [[NSButton alloc] initWithFrame: buttonRect];
      [_replaceMediaButton setTitle: _(@"Replace Media...")];
      [_replaceMediaButton setButtonType: NSMomentaryPushButton];
      [_replaceMediaButton setBezelStyle: NSRoundedBezelStyle];
      [_replaceMediaButton setTarget: self];
      [_replaceMediaButton setAction: @selector(replaceMedia:)];
      [_contentView addSubview: _replaceMediaButton];
      [_replaceMediaButton release];
    }

  y -= kRowHeight + 4;
  [self addRowLabel: _(@"Volume:") atY: y];
  _volumeSlider = [self makeSliderAtY: y getter: @selector(volume) setter: @selector(setVolume:)];
  _volumeField = [self makeValueFieldRightOf: _volumeSlider atY: y width: kFieldWidth];
  [_contentView addSubview: _volumeSlider];
  [_volumeSlider release];
  [_contentView addSubview: _volumeField];
  [_volumeField release];
  [_volumeSlider setDoubleValue: _currentClip.volume];
  [self showValue: _currentClip.volume inField: _volumeField];

  _volumeKeyframeButton = [[NSButton alloc] initWithFrame: NSMakeRect(NSMaxX(_volumeSlider.frame) + kControlGap, y, kKeyframeButtonWidth, kRowHeight)];
  [_volumeKeyframeButton setTitle: @"K"];
  [_volumeKeyframeButton setToolTip: _(@"Key the volume at the playhead")];
  [_volumeKeyframeButton setButtonType: NSOnOffButton];
  [_volumeKeyframeButton setBezelStyle: NSRegularSquareBezelStyle];
  [_volumeKeyframeButton setFont: [NSFont systemFontOfSize: 10]];
  [_volumeKeyframeButton setTarget: self];
  [_volumeKeyframeButton setAction: @selector(keyframeButtonClicked:)];
  [_contentView addSubview: _volumeKeyframeButton];
  [_volumeKeyframeButton release];

  /* Audio Gain section (SPEC 40): boost/reduce audio level beyond normal */
  if (!_currentClip.isTitleClip)
    {
      y -= kRowHeight + 4;
      NSRect gainLabelRect = NSMakeRect(kMargin, y, kLabelWidth, kRowHeight);
      NSTextField *gainLabel = [self makeLabeledField: _(@"Gain:") frame: gainLabelRect];
      [_contentView addSubview: gainLabel];

      _audioGainSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth, y, [self sliderWidth], kRowHeight)];
      _audioGainSlider.minValue = 0.0;
      _audioGainSlider.maxValue = 4.0;
      _audioGainSlider.continuous = YES;
      _audioGainSlider.target = self;
      _audioGainSlider.action = @selector(audioGainChanged:);
      [_contentView addSubview: _audioGainSlider];

      _audioGainField = [self makeValueFieldRightOf: _audioGainSlider atY: y width: kFieldWidth];
      [_contentView addSubview: _audioGainField];
      double linearGain = _currentClip.audioGain;
      double gainDb = 20.0 * log10(MAX(0.001, linearGain));
      [_audioGainSlider setDoubleValue: linearGain];
      [_audioGainField setStringValue: [NSString stringWithFormat: @"%.1f dB", gainDb]];
      [_audioGainSlider release];
      [_audioGainField release];
    }

  y -= kRowHeight + 4;
  [self addRowLabel: _(@"Speed:") atY: y];
  _speedSlider = [self makeSliderAtY: y getter: @selector(speed) setter: @selector(setSpeed:)];
  _speedSlider.minValue = 0.1;
  _speedSlider.maxValue = 4.0;
  _speedField = [self makeValueFieldRightOf: _speedSlider atY: y width: kFieldWidth];
  [_contentView addSubview: _speedSlider];
  [_speedSlider release];
  [_contentView addSubview: _speedField];
  [_speedField release];
  [_speedSlider setDoubleValue: _currentClip.speed];
  [self showValue: _currentClip.speed inField: _speedField];

  /* How the clip's keyed values travel between keys: one choice for all
   * of them, which is what easing a move or a fade in and out needs. */
  y -= kRowHeight + 4;
  [self addRowLabel: _(@"Keys:") atY: y];
  _keyframeStylePopup =
    [[NSPopUpButton alloc] initWithFrame:
      NSMakeRect(kMargin + kLabelWidth, y, [self sliderWidth], kRowHeight)
                               pullsDown: NO];
  [_keyframeStylePopup addItemsWithTitles: @[ _(@"Straight"), _(@"Smooth"), _(@"Hold") ]];
  [_keyframeStylePopup setFont: [NSFont systemFontOfSize: 11]];
  [_keyframeStylePopup setTarget: self];
  [_keyframeStylePopup setAction: @selector(keyframeStyleChanged:)];
  [_keyframeStylePopup selectItemAtIndex: [self keyframeStyleOfClip: _currentClip]];
  [_contentView addSubview: _keyframeStylePopup];
  [_keyframeStylePopup release];

  /* The speeds an editor reaches for, so nobody has to aim a slider at
   * exactly half speed (SPEC 18). */
  y -= kRowHeight + 4;
  [self addRowLabel: _(@"Preset:") atY: y];
  _speedPresetPopup =
    [[NSPopUpButton alloc] initWithFrame:
      NSMakeRect(kMargin + kLabelWidth, y, [self sliderWidth], kRowHeight)
                               pullsDown: NO];
  /* Tags are the speed in hundredths. */
  NSArray *speeds = @[ @[ @"0.25x", @25 ], @[ @"0.5x", @50 ],
                       @[ _(@"Normal"), @100 ], @[ @"2x", @200 ],
                       @[ @"4x", @400 ] ];
  for (NSArray *speed in speeds)
    {
      [_speedPresetPopup addItemWithTitle: speed[0]];
      [[_speedPresetPopup lastItem] setTag: [speed[1] integerValue]];
    }
  [_speedPresetPopup setTarget: self];
  [_speedPresetPopup setAction: @selector(speedPresetChanged:)];
  [_speedPresetPopup setFont: [NSFont systemFontOfSize: 11]];
  [self selectSpeedPresetForSpeed: _currentClip.speed];
  [_contentView addSubview: _speedPresetPopup];
  [_speedPresetPopup release];

  if (!_currentClip.isTitleClip)
    {
      y -= kRowHeight + 4;
      _reverseCheckbox = [[NSButton alloc] initWithFrame:
        NSMakeRect(kMargin, y, [self rowWidth], kRowHeight)];
      [_reverseCheckbox setButtonType: NSSwitchButton];
      [_reverseCheckbox setTitle: _(@"Play Backwards")];
      [_reverseCheckbox setFont: [NSFont systemFontOfSize: 11]];
      [_reverseCheckbox setState:
        _currentClip.isReversed ? NSOnState : NSOffState];
      [_reverseCheckbox setTarget: self];
      [_reverseCheckbox setAction: @selector(reverseChanged:)];
      [_contentView addSubview: _reverseCheckbox];
      [_reverseCheckbox release];
    }

  /* Speed keyframe section (SPEC 18) */
  if (!_currentClip.isTitleClip)
    {
      y -= kRowHeight + 4;
      BOOL hasSpeedKeyframes = [_currentClip.speedKeyframes count] > 0;
      _speedStatusField = [self makeLabeledField: @""
                                           frame: NSMakeRect(kMargin, y, [self rowWidth], kRowHeight)];
      [_speedStatusField setTextColor: [NSColor secondaryLabelColor]];
      [_speedStatusField setStringValue: hasSpeedKeyframes
          ? ([_currentClip.speedKeyframes count] == 1
             ? _(@"Speed: 1 keyframe")
             : [NSString stringWithFormat: _(@"Speed: %lu keyframes"),
                         (unsigned long)[_currentClip.speedKeyframes count]])
          : _(@"Speed: Constant")];
      [_contentView addSubview: _speedStatusField];
      [_speedStatusField release];

      y -= kRowHeight + 4;
      _addSpeedKeyframeButton = [[NSButton alloc] initWithFrame: NSMakeRect(kMargin, y, [self rowWidth], kRowHeight)];
      [_addSpeedKeyframeButton setTitle: _(@"Add Speed Keyframe")];
      [_addSpeedKeyframeButton setButtonType: NSMomentaryPushButton];
      [_addSpeedKeyframeButton setTarget: self];
      [_addSpeedKeyframeButton setAction: @selector(addSpeedKeyframe:)];
      [_addSpeedKeyframeButton setFont: [NSFont systemFontOfSize: 11]];
      [_contentView addSubview: _addSpeedKeyframeButton];
      [_addSpeedKeyframeButton release];

      /* A freeze frame holds one picture; speed and direction would do
       * nothing to it. */
      if (_currentClip.isFrozen)
        for (NSControl *control in @[ _speedSlider, _speedField,
                                      _speedPresetPopup, _reverseCheckbox,
                                      _addSpeedKeyframeButton ])
          [control setEnabled: NO];

      if (hasSpeedKeyframes)
        {
          y -= kGroupSpacing;
          y = [self addGroupHeader: _(@"Speed Keyframes") atY: y];
          for (VESpeedKeyframe *skf in _currentClip.speedKeyframes)
            {
              y -= kRowHeight + 2;
              NSRect kfRect = NSMakeRect(kMargin + 10, y, [self rowWidth] - 10, kRowHeight);
              NSView *kfRow = [[NSView alloc] initWithFrame: kfRect];
              [kfRow setAutoresizingMask: NSViewWidthSizable];

              NSTextField *timeLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 50, kRowHeight)];
              [timeLabel setEditable: NO];
              [timeLabel setBordered: NO];
              [timeLabel setDrawsBackground: NO];
              [timeLabel setFont: [NSFont systemFontOfSize: 10]];
              [timeLabel setStringValue: [NSString stringWithFormat: @"%.2fs", skf.time]];
              [kfRow addSubview: timeLabel];
              [timeLabel release];

              NSTextField *speedLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(55, 0, 60, kRowHeight)];
              [speedLabel setEditable: YES];
              [speedLabel setBordered: YES];
              [speedLabel setFont: [NSFont systemFontOfSize: 10]];
              [speedLabel setStringValue: [NSString stringWithFormat: @"%.2fx", skf.speed]];
              speedLabel.tag = (NSInteger)(skf.time * 1000);
              [speedLabel setAction: @selector(speedKeyframeSpeedChanged:)];
              [speedLabel setTarget: self];
              [kfRow addSubview: speedLabel];
              [speedLabel release];

              NSButton *deleteBtn = [[NSButton alloc] initWithFrame: NSMakeRect(120, 0, 20, kRowHeight)];
              [deleteBtn setTitle: @"x"];
              [deleteBtn setButtonType: NSMomentaryPushButton];
              [deleteBtn setBezelStyle: NSRegularSquareBezelStyle];
              [deleteBtn setFont: [NSFont systemFontOfSize: 10]];
              [deleteBtn setTag: (NSInteger)(skf.time * 1000)];
              [deleteBtn setTarget: self];
              [deleteBtn setAction: @selector(removeSpeedKeyframe:)];
              [kfRow addSubview: deleteBtn];
              [deleteBtn release];

              [_contentView addSubview: kfRow];
              [kfRow release];
            }
        }
    }

  y -= kRowHeight + 4;
  [self addRowLabel: _(@"Opacity:") atY: y];
  _opacitySlider = [self makeSliderAtY: y getter: @selector(opacity) setter: @selector(setOpacity:)];
  _opacitySlider.minValue = 0.0;
  _opacitySlider.maxValue = 1.0;
  _opacityField = [self makeValueFieldRightOf: _opacitySlider atY: y width: kFieldWidth];
  [_contentView addSubview: _opacitySlider];
  [_opacitySlider release];
  [_contentView addSubview: _opacityField];
  [_opacityField release];
  [_opacitySlider setDoubleValue: _currentClip.opacity];
  [self showValue: _currentClip.opacity inField: _opacityField];

  _opacityKeyframeButton = [[NSButton alloc] initWithFrame: NSMakeRect(NSMaxX(_opacitySlider.frame) + kControlGap, y, kKeyframeButtonWidth, kRowHeight)];
  [_opacityKeyframeButton setTitle: @"K"];
  [_opacityKeyframeButton setToolTip: _(@"Key the opacity at the playhead")];
  [_opacityKeyframeButton setButtonType: NSOnOffButton];
  [_opacityKeyframeButton setBezelStyle: NSRegularSquareBezelStyle];
  [_opacityKeyframeButton setFont: [NSFont systemFontOfSize: 10]];
  [_opacityKeyframeButton setTarget: self];
  [_opacityKeyframeButton setAction: @selector(keyframeButtonClicked:)];
  [_contentView addSubview: _opacityKeyframeButton];
  [_opacityKeyframeButton release];

  y -= kRowHeight + 4;
  NSTextField *opacityFadeInLabel = [self makeLabeledField: _(@"Fade In:") frame: NSMakeRect(kMargin, y, kLabelWidth, kRowHeight)];
  [_contentView addSubview: opacityFadeInLabel];
  _opacityFadeInSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth, y, [self sliderWidth], kRowHeight)];
  _opacityFadeInSlider.minValue = 0.0;
  _opacityFadeInSlider.maxValue = 5.0;
  _opacityFadeInSlider.continuous = YES;
  _opacityFadeInSlider.target = self;
  _opacityFadeInSlider.action = @selector(sliderChanged:);
  [_contentView addSubview: _opacityFadeInSlider];
  _opacityFadeInField = [self makeValueFieldRightOf: _opacityFadeInSlider atY: y width: kFieldWidth];
  [_contentView addSubview: _opacityFadeInField];
  [_opacityFadeInField release];
  [_opacityFadeInSlider setDoubleValue: _currentClip.opacityFadeInDuration];
  [_opacityFadeInField setStringValue: [NSString stringWithFormat: @"%.1f", _currentClip.opacityFadeInDuration]];
  [_opacityFadeInSlider release];

  y -= kRowHeight + 4;
  NSTextField *opacityFadeOutLabel = [self makeLabeledField: _(@"Fade Out:") frame: NSMakeRect(kMargin, y, kLabelWidth, kRowHeight)];
  [_contentView addSubview: opacityFadeOutLabel];
  _opacityFadeOutSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth, y, [self sliderWidth], kRowHeight)];
  _opacityFadeOutSlider.minValue = 0.0;
  _opacityFadeOutSlider.maxValue = 5.0;
  _opacityFadeOutSlider.continuous = YES;
  _opacityFadeOutSlider.target = self;
  _opacityFadeOutSlider.action = @selector(sliderChanged:);
  [_contentView addSubview: _opacityFadeOutSlider];
  _opacityFadeOutField = [self makeValueFieldRightOf: _opacityFadeOutSlider atY: y width: kFieldWidth];
  [_contentView addSubview: _opacityFadeOutField];
  [_opacityFadeOutField release];
  [_opacityFadeOutSlider setDoubleValue: _currentClip.opacityFadeOutDuration];
  [_opacityFadeOutField setStringValue: [NSString stringWithFormat: @"%.1f", _currentClip.opacityFadeOutDuration]];
  [_opacityFadeOutSlider release];

  y -= kRowHeight + 4;
  [self addRowLabel: _(@"From Black:") atY: y];
  _fadeInSlider = [self makeSliderAtY: y getter: NULL setter: NULL];
  _fadeInSlider.minValue = 0.0;
  _fadeInSlider.maxValue = 5.0;
  _fadeInField = [self makeValueFieldRightOf: _fadeInSlider atY: y width: kFieldWidth];
  [_contentView addSubview: _fadeInSlider];
  [_fadeInSlider release];
  [_contentView addSubview: _fadeInField];
  [_fadeInField release];
  [_fadeInSlider setDoubleValue: _currentClip.fadeInSeconds];
  [self showValue: _currentClip.fadeInSeconds inField: _fadeInField];

  y -= kRowHeight + 4;
  [self addRowLabel: _(@"To Black:") atY: y];
  _fadeOutSlider = [self makeSliderAtY: y getter: NULL setter: NULL];
  _fadeOutSlider.minValue = 0.0;
  _fadeOutSlider.maxValue = 5.0;
  _fadeOutField = [self makeValueFieldRightOf: _fadeOutSlider atY: y width: kFieldWidth];
  [_contentView addSubview: _fadeOutSlider];
  [_fadeOutSlider release];
  [_contentView addSubview: _fadeOutField];
  [_fadeOutField release];
  [_fadeOutSlider setDoubleValue: _currentClip.fadeOutSeconds];
  [self showValue: _currentClip.fadeOutSeconds inField: _fadeOutField];

  /* Video Stabilization section */
  if (!_currentClip.isTitleClip)
    {
      y -= kGroupSpacing;
      y = [self addGroupHeader: _(@"Stabilization") atY: y];

      y -= kRowHeight + 4;
      _stabilizationCheckbox = [[NSButton alloc] initWithFrame: NSMakeRect(kMargin, y, [self rowWidth], kRowHeight)];
      [_stabilizationCheckbox setTitle: _(@"Enable Stabilization")];
      [_stabilizationCheckbox setButtonType: NSSwitchButton];
      [_stabilizationCheckbox setTarget: self];
      [_stabilizationCheckbox setAction: @selector(stabilizationChanged:)];
      [_stabilizationCheckbox setState: _currentClip.stabilizationEnabled ? NSOnState : NSOffState];
      [_contentView addSubview: _stabilizationCheckbox];
      [_stabilizationCheckbox release];
    }

  /* Color Label section */
  y -= kGroupSpacing;
  y = [self addGroupHeader: _(@"Label") atY: y];

  y -= kRowHeight + 4;
  NSRect labelLabelRect = NSMakeRect(kMargin, y, kLabelWidth, kRowHeight);
  NSTextField *labelLabel = [self makeLabeledField: _(@"Color:") frame: labelLabelRect];
  [_contentView addSubview: labelLabel];

  _colorLabelPopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth, y, 140, 20)
                                             pullsDown: NO];
  [VEMenuChoices addLabelColorsToMenu: [_colorLabelPopup menu]
                            target: self
                            action: @selector(colorLabelChanged:)];
  [_contentView addSubview: _colorLabelPopup];
  NSInteger labelIndex = [_colorLabelPopup indexOfItemWithRepresentedObject:
    [_currentClip.colorLabelHex uppercaseString]];
  [_colorLabelPopup selectItemAtIndex: MAX(labelIndex, 0)];
  [_colorLabelPopup release];

  /* Positioning section for overlay clips (SPEC 11) */
  if ([self clipIsOnOverlayTrack: _currentClip])
    {
      y -= kRowHeight + 4;
      y = [self addGroupHeader: _(@"Positioning") atY: y];

      y -= kRowHeight + 4;
      NSRect xLabelRect = NSMakeRect(kMargin, y, kLabelWidth, kRowHeight);
      NSTextField *xLabel = [self makeLabeledField: _(@"X Position") frame: xLabelRect];
      [_contentView addSubview: xLabel];

      _positionXSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth, y, [self sliderWidth], kRowHeight)];
      _positionXSlider.minValue = -1.0;
      _positionXSlider.maxValue = 1.0;
      _positionXSlider.continuous = YES;
      _positionXSlider.target = self;
      _positionXSlider.action = @selector(sliderChanged:);
      [_contentView addSubview: _positionXSlider];
      [_positionXSlider release];

      _positionXField = [self makeValueFieldRightOf: _positionXSlider atY: y width: kFieldWidth];
      [_contentView addSubview: _positionXField];
      [_positionXField release];
      double posX = _currentClip.positionXKeyframes.isEmpty ? 0.0 : [_currentClip.positionXKeyframes valueAtTime: 0];
      [_positionXSlider setDoubleValue: posX];
      [_positionXField setStringValue: [NSString stringWithFormat: @"%.1f", posX]];

      y -= kRowHeight + 4;
      NSRect yLabelRect = NSMakeRect(kMargin, y, kLabelWidth, kRowHeight);
      NSTextField *yLabel = [self makeLabeledField: _(@"Y Position") frame: yLabelRect];
      [_contentView addSubview: yLabel];

      _positionYSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth, y, [self sliderWidth], kRowHeight)];
      _positionYSlider.minValue = -1.0;
      _positionYSlider.maxValue = 1.0;
      _positionYSlider.continuous = YES;
      _positionYSlider.target = self;
      _positionYSlider.action = @selector(sliderChanged:);
      [_contentView addSubview: _positionYSlider];
      [_positionYSlider release];

      _positionYField = [self makeValueFieldRightOf: _positionYSlider atY: y width: kFieldWidth];
      [_contentView addSubview: _positionYField];
      [_positionYField release];
      double posY = _currentClip.positionYKeyframes.isEmpty ? 0.0 : [_currentClip.positionYKeyframes valueAtTime: 0];
      [_positionYSlider setDoubleValue: posY];
      [_positionYField setStringValue: [NSString stringWithFormat: @"%.1f", posY]];

      y -= kRowHeight + 4;
      [self addRowLabel: _(@"Scale") atY: y];
      _scaleSlider = [self geometrySliderAtY: y
                                    minValue: 0.1
                                    maxValue: 4.0];
      _scaleField = [self makeValueFieldRightOf: _scaleSlider atY: y
                                          width: kFieldWidth];
      [_contentView addSubview: _scaleField];
      [_scaleField release];
      double scaleValue = _currentClip.scaleKeyframes.isEmpty
        ? 1.0 : [_currentClip.scaleKeyframes valueAtTime: 0];
      [_scaleSlider setDoubleValue: scaleValue];
      [_scaleField setStringValue:
        [NSString stringWithFormat: @"%.2f", scaleValue]];

      y -= kRowHeight + 4;
      [self addRowLabel: _(@"Rotation") atY: y];
      _rotationSlider = [self geometrySliderAtY: y
                                       minValue: -180.0
                                       maxValue: 180.0];
      _rotationField = [self makeValueFieldRightOf: _rotationSlider atY: y
                                             width: kFieldWidth];
      [_contentView addSubview: _rotationField];
      [_rotationField release];
      double rotationValue = _currentClip.rotationKeyframes.isEmpty
        ? 0.0 : [_currentClip.rotationKeyframes valueAtTime: 0];
      [_rotationSlider setDoubleValue: rotationValue];
      [_rotationField setStringValue:
        [NSString stringWithFormat: _(@"%.0f deg"), rotationValue]];

      y -= kRowHeight + 4;
      NSRect blendLabelRect = NSMakeRect(kMargin, y, kLabelWidth, kRowHeight);
      NSTextField *blendLabel = [self makeLabeledField: _(@"Blend Mode") frame: blendLabelRect];
      [_contentView addSubview: blendLabel];

      NSPopUpButton *blendModePopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth, y, 140, 20)
                                                                 pullsDown: NO];
      NSArray *blendModes = @[
        @[ _(@"Normal"), @(VEBlendModeNormal) ],
        @[ _(@"Multiply"), @(VEBlendModeMultiply) ],
        @[ _(@"Screen"), @(VEBlendModeScreen) ],
        @[ _(@"Overlay"), @(VEBlendModeOverlay) ],
        @[ _(@"Soft Light"), @(VEBlendModeSoftLight) ],
        @[ _(@"Hard Light"), @(VEBlendModeHardLight) ],
        @[ _(@"Difference"), @(VEBlendModeDifference) ],
        @[ _(@"Exclusion"), @(VEBlendModeExclusion) ]
      ];
      for (NSArray *mode in blendModes)
        {
          [blendModePopup addItemWithTitle: mode[0]];
          [[blendModePopup lastItem] setTag: [mode[1] integerValue]];
        }
      [blendModePopup setTarget: self];
      [blendModePopup setAction: @selector(blendModeChanged:)];
      [_contentView addSubview: blendModePopup];
      [blendModePopup selectItemWithTag: _currentClip.blendMode];
      [blendModePopup release];
    }

  if (_currentClip.isTitleClip)
    {
      y -= kGroupSpacing;
      y = [self addGroupHeader: _(@"Title") atY: y];
      y -= kRowHeight + 4;

      [self addRowLabel: _(@"Text:") atY: y];
      NSRect tf = NSMakeRect(kMargin + kLabelWidth, y,
                             [self rowWidth] - kLabelWidth, kRowHeight);
      _titleTextField = [[NSTextField alloc] initWithFrame: tf];
      [_titleTextField setFont: [NSFont systemFontOfSize: 11]];
      _titleTextField.stringValue = _currentClip.titlePayload[VETitleTextKey] ?: @"";
      [_titleTextField setTarget: self];
      [_titleTextField setAction: @selector(titleTextChanged:)];
      [_contentView addSubview: _titleTextField];
      [_titleTextField release];
    }
  else
    {
      BOOL hasVideoEffects = [_currentClip.effects count] > 0;

      y -= kGroupSpacing;
      y = [self addGroupHeader: _(@"Effects") atY: y];

      if (!hasVideoEffects)
        {
          y -= kRowHeight + 4;
          NSRect labelRect = NSMakeRect(kMargin, y, [self rowWidth], kRowHeight);
          NSTextField *lbl = [[NSTextField alloc] initWithFrame: labelRect];
          [lbl setStringValue: _(@"No effects applied")];
          [lbl setEditable: NO];
          [lbl setBordered: NO];
          [lbl setDrawsBackground: NO];
          [lbl setFont: [NSFont systemFontOfSize: 11]];
          [lbl setTextColor: [NSColor secondaryLabelColor]];
          [_contentView addSubview: lbl];
          [lbl release];
        }
      else
        {
          for (NSUInteger i = 0; i < [_currentClip.effects count]; i++)
            {
              VEEffect *effect = _currentClip.effects[i];
              y -= kRowHeight + 4;
              NSRect efLabelRect = NSMakeRect(kMargin, y, [self rowWidth], kRowHeight);
              NSTextField *efLabel = [[NSTextField alloc] initWithFrame: efLabelRect];
              NSString *effectName = [VEEffectCatalog humanLabelForEffectID: effect.effectID];
              [efLabel setStringValue: _(effectName ?: effect.effectID)];
              [efLabel setEditable: NO];
              [efLabel setBordered: NO];
              [efLabel setDrawsBackground: NO];
              [efLabel setFont: [NSFont boldSystemFontOfSize: 11]];
              [_contentView addSubview: efLabel];
              [efLabel release];

              VEEffectDefinition *def = [VEEffectCatalog definitionForEffectID: effect.effectID];
              NSUInteger parameterIndex = 0;
              for (VEEffectParameterSpec *spec in def.parameters)
                {
                  y -= kRowHeight + 4;
                  /* Parameter names are keys; the strings file gives them words. */
                  [self addRowLabel: _(spec.name) atY: y];
                  NSSlider *sl = [self makeSliderAtY: y getter: NULL setter: NULL];
                  sl.tag = [self tagForEffectAtIndex: i
                                      parameterIndex: parameterIndex];
                  [sl setTarget: self];
                  [sl setAction: @selector(effectSliderChanged:)];
                  sl.minValue = spec.minimumValue;
                  sl.maxValue = spec.maximumValue;
                  [sl setDoubleValue: [effect valueForParameterNamed: spec.name]];
                  [_contentView addSubview: sl];
                  parameterIndex++;
                }
              if (def.needsFile)
                {
                  y -= kRowHeight + 4;
                  NSButton *choose = [[NSButton alloc] initWithFrame:
                    NSMakeRect(kMargin, y, [self rowWidth],
                               kRowHeight)];
                  NSString *file = [effect.filePath lastPathComponent];
                  [choose setTitle: [file length] > 0
                    ? [NSString stringWithFormat: _(@"File: %@"), file]
                    : _(@"Choose File...")];
                  [choose setButtonType: NSMomentaryPushButton];
                  [choose setFont: [NSFont systemFontOfSize: 11]];
                  [choose setTag: i];
                  [choose setTarget: self];
                  [choose setAction: @selector(chooseEffectFile:)];
                  [_contentView addSubview: choose];
                  [choose release];
                }
            }
        }

      y -= kRowHeight + 4;
      NSButton *colorGradeButton = [[NSButton alloc] initWithFrame: NSMakeRect(kMargin, y, [self rowWidth], kRowHeight)];
      [colorGradeButton setTitle: _(@"Color Grade...")];
      [colorGradeButton setButtonType: NSMomentaryPushButton];
      [colorGradeButton setTarget: self];
      [colorGradeButton setAction: @selector(addColorGradeEffect:)];
      [colorGradeButton setFont: [NSFont systemFontOfSize: 11]];
      [_contentView addSubview: colorGradeButton];
      [colorGradeButton release];

      y -= kRowHeight + 4;
      NSButton *addVideoEffectButton = [[NSButton alloc] initWithFrame: NSMakeRect(kMargin, y, [self rowWidth], kRowHeight)];
      [addVideoEffectButton setTitle: _(@"Add Effect")];
      [addVideoEffectButton setButtonType: NSMomentaryPushButton];
      [addVideoEffectButton setTarget: self];
      [addVideoEffectButton setAction: @selector(addVideoEffect:)];
      [addVideoEffectButton setFont: [NSFont systemFontOfSize: 11]];
      [_contentView addSubview: addVideoEffectButton];
      [addVideoEffectButton release];
    }

  /* Audio Effects section (SPEC 19) */
  if (!_currentClip.isTitleClip)
    {
      y -= kGroupSpacing;
      y = [self addGroupHeader: _(@"Audio Effects") atY: y];

      BOOL hasAudioEffects = [_currentClip.audioEffects count] > 0;

      if (!hasAudioEffects)
        {
          y -= kRowHeight + 4;
          NSRect labelRect = NSMakeRect(kMargin, y, [self rowWidth], kRowHeight);
          NSTextField *lbl = [[NSTextField alloc] initWithFrame: labelRect];
          [lbl setStringValue: _(@"No audio effects applied")];
          [lbl setEditable: NO];
          [lbl setBordered: NO];
          [lbl setDrawsBackground: NO];
          [lbl setFont: [NSFont systemFontOfSize: 11]];
          [lbl setTextColor: [NSColor secondaryLabelColor]];
          [_contentView addSubview: lbl];
          [lbl release];
        }
      else
        {
          for (NSUInteger i = 0; i < [_currentClip.audioEffects count]; i++)
            {
              VEAudioEffect *ae = _currentClip.audioEffects[i];
              y -= kRowHeight + 4;
              NSRect efLabelRect = NSMakeRect(kMargin, y, [self rowWidth], kRowHeight);
              NSTextField *efLabel = [[NSTextField alloc] initWithFrame: efLabelRect];
              [efLabel setStringValue: [VEAudioEffect humanLabelForType: ae.effectType]];
              [efLabel setEditable: NO];
              [efLabel setBordered: NO];
              [efLabel setDrawsBackground: NO];
              [efLabel setFont: [NSFont boldSystemFontOfSize: 11]];
              [_contentView addSubview: efLabel];
              [efLabel release];

              [self addAudioEffectParameterSlidersForEffect:ae atIndex:i atY:&y];
            }
        }

      y -= kRowHeight + 4;
      _addAudioEffectButton = [[NSButton alloc] initWithFrame: NSMakeRect(kMargin, y, [self rowWidth], kRowHeight)];
      [_addAudioEffectButton setTitle: _(@"Add Effect")];
      [_addAudioEffectButton setButtonType: NSMomentaryPushButton];
      [_addAudioEffectButton setTarget: self];
      [_addAudioEffectButton setAction: @selector(addAudioEffect:)];
      [_addAudioEffectButton setFont: [NSFont systemFontOfSize: 11]];
      [_contentView addSubview: _addAudioEffectButton];
      [_addAudioEffectButton release];
    }

  y -= kGroupSpacing;
  y = [self addGroupHeader: _(@"Transitions") atY: y];

  y -= kRowHeight + 4;
  [self addRowLabel: _(@"In:") atY: y];
  VETransitionModel *into = [self transitionInto: VETransitionEdgeIn];
  _transitionInPopup = [self transitionPopupAtY: y showing: into];
  _transitionInDurationField = [self transitionDurationFieldAtY: y
                                                        showing: into];

  y -= kRowHeight + 4;
  [self addRowLabel: _(@"Out:") atY: y];
  VETransitionModel *outOf = [self transitionInto: VETransitionEdgeOut];
  _transitionOutPopup = [self transitionPopupAtY: y showing: outOf];
  _transitionOutDurationField = [self transitionDurationFieldAtY: y
                                                         showing: outOf];

  /* Audio Ducking section (SPEC 20) */
  y -= kGroupSpacing;
  y = [self addGroupHeader: _(@"Audio Ducking") atY: y];

  y -= kRowHeight + 4;
  _duckingCheckbox = [[NSButton alloc] initWithFrame: NSMakeRect(kMargin, y, [self rowWidth], kRowHeight)];
  [_duckingCheckbox setTitle: _(@"Enable Ducking")];
  [_duckingCheckbox setButtonType: NSSwitchButton];
  [_duckingCheckbox setTarget: self];
  [_duckingCheckbox setAction: @selector(duckingChanged:)];
  [_contentView addSubview: _duckingCheckbox];
  [_duckingCheckbox release];

  VEDuckingEffect *de = _currentClip.duckingEffect;
  BOOL duckingEnabled = (de != nil && de.isEnabled);
  [_duckingCheckbox setState: duckingEnabled ? NSOnState : NSOffState];

  y -= kRowHeight + 4;
  NSRect amountLabelRect = NSMakeRect(kMargin, y, kLabelWidth, kRowHeight);
  NSTextField *amountLabel = [self makeLabeledField: _(@"Reduction:") frame: amountLabelRect];
  [_contentView addSubview: amountLabel];

  _duckingAmountSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth, y, [self sliderWidth], kRowHeight)];
  _duckingAmountSlider.minValue = 0.0;
  _duckingAmountSlider.maxValue = 1.0;
  _duckingAmountSlider.continuous = YES;
  _duckingAmountSlider.target = self;
  _duckingAmountSlider.action = @selector(duckingChanged:);
  [_contentView addSubview: _duckingAmountSlider];
  [_duckingAmountSlider release];
  _duckingAmountField = [self makeValueFieldRightOf: _duckingAmountSlider atY: y width: kFieldWidth];
  [_contentView addSubview: _duckingAmountField];
  [_duckingAmountField release];
  double reduction = duckingEnabled ? de.reduction : 0.5;
  [_duckingAmountSlider setDoubleValue: reduction];
  double dbReduction = 20.0 * log10(MAX(0.001, 1.0 - reduction));
  [_duckingAmountField setStringValue: [NSString stringWithFormat: @"%.1f dB", dbReduction]];

  y -= kRowHeight + 4;
  NSRect transLabelRect = NSMakeRect(kMargin, y, kLabelWidth, kRowHeight);
  NSTextField *transLabel = [self makeLabeledField: _(@"Transition:") frame: transLabelRect];
  [_contentView addSubview: transLabel];

  _duckingTransitionSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth, y, [self sliderWidth], kRowHeight)];
  _duckingTransitionSlider.minValue = 0.1;
  _duckingTransitionSlider.maxValue = 2.0;
  _duckingTransitionSlider.continuous = YES;
  _duckingTransitionSlider.target = self;
  _duckingTransitionSlider.action = @selector(duckingChanged:);
  [_contentView addSubview: _duckingTransitionSlider];
  [_duckingTransitionSlider release];
  _duckingTransitionField = [self makeValueFieldRightOf: _duckingTransitionSlider atY: y width: kFieldWidth];
  [_contentView addSubview: _duckingTransitionField];
  [_duckingTransitionField release];
  double transDur = duckingEnabled ? de.transitionDuration : 0.3;
  [_duckingTransitionSlider setDoubleValue: transDur];
  [_duckingTransitionField setStringValue: [NSString stringWithFormat: @"%.1f s", transDur]];

  /* Image Motion section for still image clips (SPEC 22) */
  if ([self clipIsImageClip: _currentClip])
    {
      y -= kGroupSpacing;
      y = [self addGroupHeader: _(@"Image Motion") atY: y];

      y -= kRowHeight + 4;
      NSRect labelRect = NSMakeRect(kMargin, y, kLabelWidth, kRowHeight);
      NSTextField *label = [self makeLabeledField: _(@"Motion:") frame: labelRect];
      [_contentView addSubview: label];

      NSPopUpButton *motionPopup =
        [[NSPopUpButton alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth, y, 140, 20)
                                 pullsDown: NO];
      [VEMenuChoices addMotionPresetsToMenu: [motionPopup menu]];
      [motionPopup setTarget: self];
      [motionPopup setAction: @selector(autoMotionChanged:)];
      [_contentView addSubview: motionPopup];
      [motionPopup selectItemWithTag: _currentClip.autoMotionPreset];
      [motionPopup release];
    }

  [_contentView setNeedsDisplay: YES];
}

- (NSTextField *)makeLabeledField:(NSString *)label frame:(NSRect)frame
{
  NSTextField *result = [[NSTextField alloc] initWithFrame: frame];
  [result setEditable: NO];
  [result setBordered: NO];
  [result setDrawsBackground: NO];
  [result setFont: [NSFont systemFontOfSize: 11]];
  [result setStringValue: label];
  return result;
}

- (NSSlider *)makeSliderAtY:(CGFloat)y getter:(SEL)getter setter:(SEL)setter
{
  NSSlider *sl = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth, y,
                                                               [self sliderWidth], kRowHeight)];
  [sl setMinValue: 0.0];
  [sl setMaxValue: 1.0];
  [sl setContinuous: YES];
  [sl setTarget: self];
  [sl setAction: @selector(sliderChanged:)];
  return sl;
}

- (NSTextField *)makeValueFieldRightOf:(NSSlider *)slider atY:(CGFloat)y width:(CGFloat)width
{
  /* Every row reserves the keyframe button slot so all value fields line up
   * in one column whether or not the row has a keyframe button. */
  CGFloat x = NSMaxX(slider.frame) + kControlGap + kKeyframeButtonWidth + kControlGap;
  NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(x, y, width, kRowHeight)];
  [field setEditable: NO];
  [field setBordered: YES];
  [field setFont: [NSFont systemFontOfSize: 11]];
  return field;
}

/* Full-width rows span what is visible, not kInspectorWidth: the split
 * view gives the pane less width than it asks for, and the right margin
 * would come out narrower than the left one. */
- (CGFloat)rowWidth
{
  return NSWidth([_contentView bounds]) - 2 * kMargin;
}

/* A label in the label column: plain text from the left margin to the
 * column's edge. */
- (BOOL)isColumnLabel:(NSView *)view
{
  if (![view isKindOfClass: [NSTextField class]])
    return NO;
  NSTextField *field = (NSTextField *)view;
  return ![field isEditable] && ![field isBordered]
    && fabs(NSMinX([field frame]) - kMargin) < 0.5
    && fabs(NSMaxX([field frame]) - (kMargin + kLabelWidth)) < 0.5;
}

/* Translations can be longer than kLabelWidth: German "Verstaerkung:" ran
 * into its slider. The column widens to the widest label; what starts at
 * the column's edge moves right and gives up the same width, so the value
 * fields and buttons further right keep their places. */
- (void)widenLabelColumn
{
  CGFloat needed = 0.0;
  for (NSView *view in [_contentView subviews])
    if ([self isColumnLabel: view])
      needed = MAX(needed, [[(NSTextField *)view cell] cellSize].width);
  CGFloat delta = ceil(needed + kControlGap - kLabelWidth);
  if (delta <= 0.0)
    return;

  CGFloat columnEnd = kMargin + kLabelWidth;
  for (NSView *view in [[[_contentView subviews] copy] autorelease])
    {
      NSRect frame = [view frame];
      if ([self isColumnLabel: view])
        frame.size.width += delta;
      /* Effect parameter sliders are indented by 10 points. */
      else if (NSMinX(frame) > columnEnd - 0.5 && NSMinX(frame) < columnEnd + 10.5)
        {
          frame.origin.x += delta;
          frame.size.width -= delta;
        }
      else
        continue;
      [view setFrame: frame];
    }
}

/* The rows were designed for kInspectorWidth; sliders give up what the
 * pane lacks of it, so the value fields still end at the right margin. */
- (CGFloat)sliderWidth
{
  return kSliderWidth - ((kInspectorWidth - 2 * kMargin) - [self rowWidth]);
}

- (void)addRowLabel:(NSString *)label atY:(CGFloat)y
{
  NSTextField *field = [self makeLabeledField: label
                                        frame: NSMakeRect(kMargin, y, kLabelWidth, kRowHeight)];
  [_contentView addSubview: field];
  [field release];
}

- (void)showValue:(double)value inField:(NSTextField *)field
{
  [field setStringValue: [NSString stringWithFormat: @"%.1f", value]];
}

- (CGFloat)addGroupHeader:(NSString *)title atY:(CGFloat)y
{
  NSRect hRect = NSMakeRect(kMargin, y - 16, [self rowWidth], 16);
  NSTextField *header = [[NSTextField alloc] initWithFrame: hRect];
  [header setStringValue: title];
  [header setEditable: NO];
  [header setBordered: NO];
  [header setDrawsBackground: NO];
  [header setFont: [NSFont boldSystemFontOfSize: 12]];
  [header setTextColor: [NSColor labelColor]];
  if ([header respondsToSelector: @selector(setAccessibilityLabel:)])
    objc_msgSend(header, @selector(setAccessibilityLabel:), [NSString stringWithFormat: @"%@ property group", title]);
  [_contentView addSubview: header];
  [header release];

  NSRect lineRect = NSMakeRect(kMargin, y - 20, [self rowWidth], 1);
  NSBox *line = [[NSBox alloc] initWithFrame: lineRect];
  [line setBoxType: NSBoxSeparator];
  [line setTitlePosition: NSNoTitle];
  [_contentView addSubview: line];
  [line release];

  return y - 24;
}

#pragma mark - Actions

- (void)textDidChange:(NSNotification *)notification
{
  if (_document == nil || _document.project == nil)
    return;
  if ([notification object] == _notesTextView)
    {
      _document.project.metadata.notes = _notesTextView.string;
      [_document setDirty: YES];
    }
}

- (void)keyframeButtonClicked:(id)sender
{
  if (_currentClip == nil)
    return;
  NSButton *btn = sender;
  if (btn == _volumeKeyframeButton)
    {
      VEKeyframeAnimation *anim = _currentClip.keyframeAnimations[@"volume"];
      anim.keyframeModeEnabled = (btn.state == NSOnState);
    }
  else if (btn == _opacityKeyframeButton)
    {
      VEKeyframeAnimation *anim = _currentClip.keyframeAnimations[@"opacity"];
      anim.keyframeModeEnabled = (btn.state == NSOnState);
    }
}

- (NSSlider *)geometrySliderAtY:(CGFloat)y
                      minValue:(double)minValue
                      maxValue:(double)maxValue
{
  NSSlider *slider = [[NSSlider alloc]
    initWithFrame: NSMakeRect(kMargin + kLabelWidth, y, [self sliderWidth],
                              kRowHeight)];
  slider.minValue = minValue;
  slider.maxValue = maxValue;
  slider.continuous = YES;
  slider.target = self;
  slider.action = @selector(sliderChanged:);
  [_contentView addSubview: slider];
  [slider release];
  return slider;
}

/* Geometry goes through the command stack like every other edit, so a
 * misplaced overlay can be undone. */
- (void)setGeometry:(VEClipGeometryParameter)parameter to:(double)value
{
  VESetClipGeometryCommand *cmd =
    [[VESetClipGeometryCommand alloc] initWithTimeline: _document.project.timeline
                                                clipID: _currentClip.uniqueID
                                             parameter: parameter
                                                 value: value];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [_document.viewerController renderAtPosition:
    [_document.viewerController position]];
}

- (void)sliderChanged:(id)sender
{
  if (_currentClip == nil)
    return;
  NSSlider *sl = sender;
  double value = [sl doubleValue];

  if (sl == _scaleSlider)
    {
      [_scaleField setStringValue: [NSString stringWithFormat: @"%.2f", value]];
      [self setGeometry: VEClipGeometryScale to: value];
      return;
    }
  if (sl == _rotationSlider)
    {
      [_rotationField setStringValue:
        [NSString stringWithFormat: _(@"%.0f deg"), value]];
      [self setGeometry: VEClipGeometryRotation to: value];
      return;
    }

  if (sl == _volumeSlider)
    {
      [self showValue: value inField: _volumeField];
      if (_volumeKeyframeButton.state == NSOnState)
        {
          double playheadTime = _document.viewerController.position;
          double clipTime = playheadTime - _currentClip.timelineStart;
          if (clipTime >= 0 && clipTime <= _currentClip.timelineDuration)
            {
              [self applyClipChangeNamed: _(@"Volume Keyframe")
                           coalescingKey: [NSString stringWithFormat:
                                            @"volume-key-%.4f", clipTime]
                                mutation: ^(VEClip *clip) {
                                  [clip.volumeKeyframes setValue: value
                                                      atTime: clipTime];
                                }];
            }
        }
      else
        {
          VECommandStack *stack = _document.commandStack;
          VESetVolumeCommand *cmd =
            [[VESetVolumeCommand alloc] initWithTimeline: _document.project.timeline
                                                clipID: _currentClip.uniqueID
                                                  value: value];
          [stack executeCommand: cmd];
          [cmd release];
          [(VEMLTEngine *)_document.engine
              updateVolume: value onClipWithID: _currentClip.uniqueID];
        }
    }
  else if (sl == _speedSlider)
    {
      [self showValue: value inField: _speedField];
      VECommandStack *stack = _document.commandStack;
      VESetSpeedCommand *cmd =
        [[VESetSpeedCommand alloc] initWithTimeline: _document.project.timeline
                                            clipID: _currentClip.uniqueID
                                             value: value];
      [stack executeCommand: cmd];
      [cmd release];
      [(VEMLTEngine *)_document.engine
          updateSpeed: value onClipWithID: _currentClip.uniqueID];
      /* A changed speed changes the clip's length and moves the clips
       * behind it. Once the slider is let go, not for every step of the
       * drag: that would rebuild the whole graph each time. */
      [NSObject cancelPreviousPerformRequestsWithTarget:
                  _document.timelineController
                selector: @selector(refreshAfterModelChange:)
                  object: self];
      [_document.timelineController
        performSelector: @selector(refreshAfterModelChange:)
             withObject: self
             afterDelay: 0.0];
    }
  else if (sl == _opacitySlider)
    {
      [self showValue: value inField: _opacityField];
      if (_opacityKeyframeButton.state == NSOnState)
        {
          double playheadTime = _document.viewerController.position;
          double clipTime = playheadTime - _currentClip.timelineStart;
          if (clipTime >= 0 && clipTime <= _currentClip.timelineDuration)
            {
              [self applyClipChangeNamed: _(@"Opacity Keyframe")
                           coalescingKey: [NSString stringWithFormat:
                                            @"opacity-key-%.4f", clipTime]
                                mutation: ^(VEClip *clip) {
                                  [clip.opacityKeyframes setValue: value
                                                      atTime: clipTime];
                                }];
            }
        }
      else
        {
          VECommandStack *stack = _document.commandStack;
          VESetOpacityCommand *cmd =
            [[VESetOpacityCommand alloc] initWithTimeline: _document.project.timeline
                                                clipID: _currentClip.uniqueID
                                                  value: value];
          [stack executeCommand: cmd];
          [cmd release];
          [(VEMLTEngine *)_document.engine
              updateOpacity: value onClipWithID: _currentClip.uniqueID];
        }
    }
  else if (sl == _fadeInSlider)
    {
      [self showValue: value inField: _fadeInField];
      [self applyClipChangeNamed: _(@"Fade In")
                   coalescingKey: @"fadeInSeconds"
                        mutation: ^(VEClip *clip) {
                          clip.fadeInSeconds = value;
                        }];
      [(VEMLTEngine *)_document.engine
          updateFadeIn: value onClipWithID: _currentClip.uniqueID];
    }
  else if (sl == _fadeOutSlider)
    {
      [self showValue: value inField: _fadeOutField];
      [self applyClipChangeNamed: _(@"Fade Out")
                   coalescingKey: @"fadeOutSeconds"
                        mutation: ^(VEClip *clip) {
                          clip.fadeOutSeconds = value;
                        }];
      [(VEMLTEngine *)_document.engine
          updateFadeOut: value onClipWithID: _currentClip.uniqueID];
    }
  else if (sl == _opacityFadeInSlider)
    {
      [self applyClipChangeNamed: _(@"Opacity Fade In")
                   coalescingKey: @"opacityFadeInDuration"
                        mutation: ^(VEClip *clip) {
                          clip.opacityFadeInDuration = value;
                        }];
      [_opacityFadeInField setStringValue: [NSString stringWithFormat: @"%.1f", value]];
      [(VEMLTEngine *)_document.engine
          updateOpacityFadeIn: value onClipWithID: _currentClip.uniqueID];
    }
  else if (sl == _opacityFadeOutSlider)
    {
      [self applyClipChangeNamed: _(@"Opacity Fade Out")
                   coalescingKey: @"opacityFadeOutDuration"
                        mutation: ^(VEClip *clip) {
                          clip.opacityFadeOutDuration = value;
                        }];
      [_opacityFadeOutField setStringValue: [NSString stringWithFormat: @"%.1f", value]];
      [(VEMLTEngine *)_document.engine
          updateOpacityFadeOut: value onClipWithID: _currentClip.uniqueID];
    }
  else if (sl == _positionXSlider)
    {
      [_positionXField setStringValue: [NSString stringWithFormat: @"%.1f", value]];
      [self setGeometry: VEClipGeometryPositionX to: value];
    }
  else if (sl == _positionYSlider)
    {
      [_positionYField setStringValue: [NSString stringWithFormat: @"%.1f", value]];
      [self setGeometry: VEClipGeometryPositionY to: value];
    }
  [_document.viewerController renderAtPosition: [_document.viewerController position]];
}

/* A slider has to say both which effect it belongs to and which of its
 * numbers it moves; one tag carries both, and no effect has anywhere
 * near this many numbers. */
static const NSInteger kParametersPerEffect = 100;

- (NSInteger)tagForEffectAtIndex:(NSUInteger)effectIndex
                  parameterIndex:(NSUInteger)parameterIndex
{
  return (NSInteger) (effectIndex * kParametersPerEffect + parameterIndex);
}

- (NSSlider *)sliderForEffectAtIndex:(NSUInteger)effectIndex
                      parameterNamed:(NSString *)name
{
  if (effectIndex >= [_currentClip.effects count])
    return nil;
  VEEffect *effect = _currentClip.effects[effectIndex];
  VEEffectDefinition *def =
    [VEEffectCatalog definitionForEffectID: effect.effectID];
  NSUInteger parameterIndex = 0;
  for (VEEffectParameterSpec *spec in def.parameters)
    {
      if ([spec.name isEqualToString: name])
        break;
      parameterIndex++;
    }
  if (parameterIndex >= [def.parameters count])
    return nil;

  NSInteger tag = [self tagForEffectAtIndex: effectIndex
                             parameterIndex: parameterIndex];
  for (NSView *view in [_contentView subviews])
    if ([view isKindOfClass: [NSSlider class]]
        && [(NSSlider *) view action] == @selector(effectSliderChanged:)
        && [view tag] == tag)
      return (NSSlider *) view;
  return nil;
}

/* The file an effect works from, such as a lookup table, picked by the
 * user and put in through the command stack. */
- (void)chooseEffectFile:(id)sender
{
  NSUInteger index = (NSUInteger) [sender tag];
  if (_currentClip == nil || index >= [_currentClip.effects count])
    return;

  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setTitle: _(@"Choose Lookup Table")];
  [panel setCanChooseFiles: YES];
  [panel setCanChooseDirectories: NO];
  [panel setAllowsMultipleSelection: NO];
  [panel setAllowedFileTypes: @[ @"cube", @"3dl", @"dat", @"m3d" ]];
  if ([panel runModal] != NSOKButton || [panel URL] == nil)
    return;

  [self setFile: [[panel URL] path] forEffectAtIndex: index];
}

- (void)setFile:(NSString *)path forEffectAtIndex:(NSUInteger)index
{
  NSString *chosen = [[path copy] autorelease];
  [self applyClipChangeNamed: _(@"Lookup Table")
                    mutation: ^(VEClip *clip) {
                      if (index < [clip.effects count])
                        clip.effects[index].filePath = chosen;
                    }];
  /* The filter is built from the file, so the graph is rebuilt. */
  [_document.timelineController refreshAfterModelChange: self];
}

- (void)effectSliderChanged:(id)sender
{
  if (_currentClip == nil || ![sender isKindOfClass: [NSSlider class]])
    return;
  NSSlider *sl = (NSSlider *) sender;
  NSUInteger idx = (NSUInteger) sl.tag / kParametersPerEffect;
  NSUInteger parameterIndex = (NSUInteger) sl.tag % kParametersPerEffect;
  if (idx >= [_currentClip.effects count])
    return;

  VEEffect *effect = _currentClip.effects[idx];
  VEEffectDefinition *def = [VEEffectCatalog definitionForEffectID: effect.effectID];
  if (parameterIndex < [def.parameters count])
    {
      NSString *pname = def.parameters[parameterIndex].name;
      VECommandStack *stack = _document.commandStack;
      VESetEffectParameterCommand *cmd =
        [[VESetEffectParameterCommand alloc] initWithTimeline: _document.project.timeline
                                                       clipID: _currentClip.uniqueID
                                                  effectIndex: idx
                                               parameterNamed: pname
                                                        value: [sl doubleValue]];
      [stack executeCommand: cmd];
      [cmd release];
      [(VEMLTEngine *)_document.engine
          updateEffectAtIndex: idx onClipWithID: _currentClip.uniqueID];
      [_document.viewerController renderAtPosition: [_document.viewerController position]];
    }
}

- (void)titleTextChanged:(id)sender
{
  if (_currentClip == nil || !_currentClip.isTitleClip)
    return;
  NSTextField *tf = sender;
  VECommandStack *stack = _document.commandStack;
  VESetTitleTextCommand *cmd =
    [[VESetTitleTextCommand alloc] initWithTimeline: _document.project.timeline
                                             clipID: _currentClip.uniqueID
                                 titlePayloadMerge: @{ VETitleTextKey: tf.stringValue }];
  [stack executeCommand: cmd];
  [cmd release];
}

/* On the storyline the boundary into a clip belongs to the clip before it,
 * so In shows that boundary's transition, wherever the model keeps it. */
- (VETransitionModel *)transitionInto:(VETransitionEdge)edge
{
  if (edge == VETransitionEdgeIn)
    return [_document.project.timeline transitionBeforeClip: _currentClip];
  return _currentClip.transitionOut;
}

- (NSPopUpButton *)transitionPopupAtY:(CGFloat)y
                              showing:(VETransitionModel *)transition
{
  NSPopUpButton *popup = [[NSPopUpButton alloc]
    initWithFrame: NSMakeRect(kMargin + kLabelWidth, y,
                              [self sliderWidth] + kControlGap + kKeyframeButtonWidth,
                              kRowHeight)
        pullsDown: NO];
  [popup setFont: [NSFont systemFontOfSize: 11]];
  /* A cut is the absence of a transition, so it is offered as None. */
  [popup addItemWithTitle: _(@"None")];
  [[popup lastItem] setRepresentedObject: VETransitionCut];
  for (NSString *tid in [VETransitionModel offeredTransitionIDs])
    {
      if ([tid isEqualToString: VETransitionCut])
        continue;
      [popup addItemWithTitle:
               _([VETransitionModel displayNameForTransitionID: tid])];
      [[popup lastItem] setRepresentedObject: tid];
    }
  if (transition != nil)
    [popup selectItemAtIndex:
      MAX([popup indexOfItemWithRepresentedObject: transition.transitionID],
          0)];
  [popup setTarget: self];
  [popup setAction: @selector(transitionChanged:)];
  [_contentView addSubview: popup];
  [popup release];
  return popup;
}

- (NSTextField *)transitionDurationFieldAtY:(CGFloat)y
                                    showing:(VETransitionModel *)transition
{
  CGFloat x = kMargin + kLabelWidth + [self sliderWidth] + kControlGap
              + kKeyframeButtonWidth + kControlGap;
  NSTextField *field = [[NSTextField alloc]
    initWithFrame: NSMakeRect(x, y, kFieldWidth, kRowHeight)];
  [field setFont: [NSFont systemFontOfSize: 11]];
  [field setBordered: YES];
  [field setEditable: transition != nil];
  [field setEnabled: transition != nil];
  [field setStringValue: transition != nil
    ? [NSString stringWithFormat: @"%.2f s", transition.durationSeconds]
    : @""];
  [field setTarget: self];
  [field setAction: @selector(transitionDurationChanged:)];
  [_contentView addSubview: field];
  [field release];
  return field;
}

- (void)setTransition:(NSString *)transitionID
             duration:(double)duration
                 into:(VETransitionEdge)edge
{
  VEAddTransitionCommand *cmd =
    [[VEAddTransitionCommand alloc] initWithTimeline: _document.project.timeline
                                              clipID: _currentClip.uniqueID
                                                edge: edge
                                      transitionType: transitionID
                                     durationSeconds: duration];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  /* Overlapping transitions move every storyline clip after the boundary;
   * this also rebuilds these rows. */
  [_document.timelineController refreshAfterModelChange: self];
}

- (void)transitionChanged:(id)sender
{
  if (_currentClip == nil)
    return;
  VETransitionEdge edge = sender == _transitionInPopup
    ? VETransitionEdgeIn : VETransitionEdgeOut;
  NSString *transitionID = [[sender selectedItem] representedObject];
  VETransitionModel *current = [self transitionInto: edge];
  if (current == nil && [transitionID isEqualToString: VETransitionCut])
    return;
  [self setTransition: transitionID
             duration: current != nil ? current.durationSeconds : 1.0
                 into: edge];
}

- (void)transitionDurationChanged:(id)sender
{
  if (_currentClip == nil)
    return;
  VETransitionEdge edge = sender == _transitionInDurationField
    ? VETransitionEdgeIn : VETransitionEdgeOut;
  VETransitionModel *current = [self transitionInto: edge];
  if (current == nil)
    return;
  /* Accept a decimal comma as typed in many locales. */
  NSString *text = [[sender stringValue]
    stringByReplacingOccurrencesOfString: @"," withString: @"."];
  double duration = [text doubleValue];
  if (duration <= 0.0)
    {
      NSBeep();
      [sender setStringValue:
        [NSString stringWithFormat: @"%.2f s", current.durationSeconds]];
      return;
    }
  [self setTransition: current.transitionID
             duration: duration
                 into: edge];
}

- (void)autoMotionChanged:(id)sender
{
  if (_currentClip == nil)
    return;
  VEAutoMotionPreset preset = (VEAutoMotionPreset)[[sender selectedItem] tag];
  [self applyClipChangeNamed: _(@"Motion")
                    mutation: ^(VEClip *clip) {
                      clip.autoMotionPreset = preset;
                    }];
  [(VEMLTEngine *)_document.engine
      updateAutoMotionPreset: preset onClipWithID: _currentClip.uniqueID];
  [_document.viewerController renderAtPosition: [_document.viewerController position]];
}

- (void)duckingChanged:(id)sender
{
  if (_currentClip == nil)
    return;

  BOOL enabled = (_duckingCheckbox.state == NSOnState);
  double reduction = [_duckingAmountSlider doubleValue];
  double transitionDuration = [_duckingTransitionSlider doubleValue];

  /* Moving a slider means the user wants ducking; the command makes the
   * change, so undo finds the clip as it was. */
  if (sender != _duckingCheckbox)
    enabled = YES;

  double dbReduction = 20.0 * log10(MAX(0.001, 1.0 - reduction));
  [_duckingAmountField setStringValue: [NSString stringWithFormat: @"%.1f dB", dbReduction]];
  [_duckingTransitionField setStringValue: [NSString stringWithFormat: @"%.1f s", transitionDuration]];

  VECommandStack *stack = _document.commandStack;
  VEDuckingCommand *cmd =
    [[VEDuckingCommand alloc] initWithTimeline: _document.project.timeline
                                        clipID: _currentClip.uniqueID
                                   duckEnabled: enabled
                                      reduction: reduction
                            transitionDuration: transitionDuration];
  [stack executeCommand: cmd];
  [cmd release];
  [(VEMLTEngine *)_document.engine
       updateDuckingOnClipWithID: _currentClip.uniqueID];
  [_document.viewerController renderAtPosition: [_document.viewerController position]];
}

/* Inspector edits are edits like any other: they go through the command
 * stack, so they can be undone, mark the project as changed and reach
 * the recovery record. */
- (void)applyClipChangeNamed:(NSString *)name
                    mutation:(void (^)(VEClip *clip))mutation
{
  [self applyClipChangeNamed: name coalescingKey: nil mutation: mutation];
}

/* With a key, a stream of values from one control is one undo step. */
- (void)applyClipChangeNamed:(NSString *)name
               coalescingKey:(NSString *)key
                    mutation:(void (^)(VEClip *clip))mutation
{
  if (_currentClip == nil || _document == nil)
    return;
  VEClipStateCommand *cmd =
    [[VEClipStateCommand alloc]
        initWithTimeline: _document.project.timeline
                  clipID: _currentClip.uniqueID
                    name: name
                mutation: mutation];
  cmd.coalescingKey = key;
  [_document.commandStack executeCommand: cmd];
  [cmd release];
}

- (void)stabilizationChanged:(id)sender
{
  if (_currentClip == nil)
    return;

  BOOL enabled = (_stabilizationCheckbox.state == NSOnState);
  [self applyClipChangeNamed: _(@"Stabilization")
                    mutation: ^(VEClip *clip) {
                      clip.stabilizationEnabled = enabled;
                    }];

  [_document.viewerController renderAtPosition: [_document.viewerController position]];
}

- (void)colorLabelChanged:(id)sender
{
  if (_currentClip == nil)
    return;

  NSString *hex = [[sender selectedItem] representedObject];

  [self applyClipChangeNamed: _(@"Label Color")
                    mutation: ^(VEClip *clip) {
                      clip.colorLabelHex = hex;
                    }];
  [[NSNotificationCenter defaultCenter]
      postNotificationName: @"VEClipDidChangeNotification"
                    object: _currentClip];
}

- (void)audioGainChanged:(id)sender
{
  if (_currentClip == nil)
    return;

  double gain = [_audioGainSlider doubleValue];
  [self applyClipChangeNamed: _(@"Audio Gain")
               coalescingKey: @"audioGain"
                    mutation: ^(VEClip *clip) { clip.audioGain = gain; }];

  double gainDb = 20.0 * log10(MAX(0.001, gain));
  [_audioGainField setStringValue: [NSString stringWithFormat: @"%.1f dB", gainDb]];

  [(VEMLTEngine *)_document.engine
      updateAudioGain: gain onClipWithID: _currentClip.uniqueID];
  [_document.viewerController renderAtPosition: [_document.viewerController position]];
}

- (void)blendModeChanged:(id)sender
{
  if (_currentClip == nil)
    return;

  VEBlendMode blendMode = (VEBlendMode)[[sender selectedItem] tag];

  [self applyClipChangeNamed: _(@"Blend Mode")
                    mutation: ^(VEClip *clip) {
                      clip.blendMode = blendMode;
                    }];
  [(VEMLTEngine *)_document.engine
      updateBlendMode: blendMode onClipWithID: _currentClip.uniqueID];
  [_document.viewerController renderAtPosition: [_document.viewerController position]];
}

- (BOOL)clipIsImageClip:(VEClip *)clip
{
  if (clip == nil)
    return NO;
  if (clip.isTitleClip)
    return YES;
  if (_document == nil || _document.project == nil)
    return NO;
  VEMediaAsset *asset = [_document.project assetWithID: clip.assetID];
  return asset != nil && asset.mediaType == VEMediaTypeImage;
}

- (void)showProjectSettings
{
  if (_document == nil || _document.project == nil)
    return;

  CGFloat y = [_contentView bounds].size.height - kMargin;

  y = [self addGroupHeader: _(@"Project") atY: y];
  y -= kRowHeight + 4;

  NSRect labelRect = NSMakeRect(kMargin, y, kLabelWidth, kRowHeight);
  NSTextField *label = [self makeLabeledField: _(@"Img Duration") frame: labelRect];
  [_contentView addSubview: label];

  NSRect sliderRect = NSMakeRect(kMargin + kLabelWidth + 4, y, [self sliderWidth], kRowHeight);
  _imageDurationSlider = [[NSSlider alloc] initWithFrame: sliderRect];
  [_imageDurationSlider setMinValue: 1.0];
  [_imageDurationSlider setMaxValue: 30.0];
  [_imageDurationSlider setDoubleValue: _document.project.settings.defaultImageDuration];
  [_imageDurationSlider setContinuous: YES];
  [_imageDurationSlider setTarget: self];
  [_imageDurationSlider setAction: @selector(defaultImageDurationChanged:)];
  [_contentView addSubview: _imageDurationSlider];
  [_imageDurationSlider release];

  NSRect fieldRect = NSMakeRect(NSMaxX(_imageDurationSlider.frame) + 4, y, kFieldWidth, kRowHeight);
  _imageDurationField = [[NSTextField alloc] initWithFrame: fieldRect];
  [_imageDurationField setEditable: NO];
  [_imageDurationField setBordered: YES];
  [_imageDurationField setFont: [NSFont systemFontOfSize: 11]];
  [_imageDurationField setStringValue: [NSString stringWithFormat: @"%.1fs",
                                         _document.project.settings.defaultImageDuration]];
  [_contentView addSubview: _imageDurationField];
  [_imageDurationField release];

  y -= kRowHeight + 4;
  [self addRowLabel: _(@"Proxies") atY: y];
  _proxyModePopup = [[NSPopUpButton alloc]
    initWithFrame: NSMakeRect(kMargin + kLabelWidth + 4, y, 140, 20)
        pullsDown: NO];
  [_proxyModePopup addItemsWithTitles: @[ _(@"Automatic"), _(@"Never"), _(@"Ask") ]];
  [_proxyModePopup selectItemAtIndex: _document.project.settings.proxyMode];
  [_proxyModePopup setTarget: self];
  [_proxyModePopup setAction: @selector(proxyModeChanged:)];
  [_contentView addSubview: _proxyModePopup];
  [_proxyModePopup release];

  y -= kGroupSpacing;
  y = [self addGroupHeader: _(@"Notes") atY: y];
  y -= 60;

  NSScrollView *notesScrollView = [[NSScrollView alloc] initWithFrame: NSMakeRect(kMargin, y, [self rowWidth], 60)];
  [notesScrollView setHasVerticalScroller: YES];
  [notesScrollView setBorderType: NSBezelBorder];

  _notesTextView = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, [self rowWidth] - 2, 58)];
  [_notesTextView setMinSize: NSMakeSize(0, 0)];
  [_notesTextView setMaxSize: NSMakeSize([self rowWidth] - 2, FLT_MAX)];
  [_notesTextView setVerticallyResizable: YES];
  [_notesTextView setHorizontallyResizable: NO];
  [_notesTextView setAutoresizingMask: NSViewWidthSizable];
  [[_notesTextView textContainer] setContainerSize: NSMakeSize([self rowWidth] - 2, FLT_MAX)];
  [[_notesTextView textContainer] setWidthTracksTextView: YES];
  [_notesTextView setFont: [NSFont systemFontOfSize: 11]];
  [_notesTextView setString: _document.project.metadata.notes ?: @""];
  [_notesTextView setDelegate: self];

  [notesScrollView setDocumentView: _notesTextView];
  [_notesTextView release];
  [_contentView addSubview: notesScrollView];
  [notesScrollView release];

  y -= kGroupSpacing;
  y = [self addGroupHeader: _(@"Cache") atY: y];
  y -= kRowHeight + 4;

  NSString *cacheSizeStr = [NSByteCountFormatter stringFromByteCount: [VEThumbnailCache sharedCache].cacheSize countStyle: NSByteCountFormatterCountStyleFile];
  NSRect cacheSizeRect = NSMakeRect(kMargin, y, [self rowWidth], kRowHeight);
  NSTextField *cacheSizeLabel = [[NSTextField alloc] initWithFrame: cacheSizeRect];
  [cacheSizeLabel setStringValue: [NSString stringWithFormat: _(@"Thumbnail cache: %@"), cacheSizeStr]];
  [cacheSizeLabel setEditable: NO];
  [cacheSizeLabel setBordered: NO];
  [cacheSizeLabel setDrawsBackground: NO];
  [cacheSizeLabel setFont: [NSFont systemFontOfSize: 11]];
  [cacheSizeLabel setTextColor: [NSColor secondaryLabelColor]];
  [_contentView addSubview: cacheSizeLabel];
  [cacheSizeLabel release];

  y -= kRowHeight + 4;

  NSRect clearButtonRect = NSMakeRect(kMargin, y, [self rowWidth], kRowHeight);
  NSButton *clearCacheButton = [[NSButton alloc] initWithFrame: clearButtonRect];
  [clearCacheButton setTitle: _(@"Clear Thumbnail Cache")];
  [clearCacheButton setButtonType: NSMomentaryPushButton];
  [clearCacheButton setTarget: self];
  [clearCacheButton setAction: @selector(clearThumbnailCache:)];
  [clearCacheButton setFont: [NSFont systemFontOfSize: 11]];
  [_contentView addSubview: clearCacheButton];
  [clearCacheButton release];

  y -= kRowHeight + 4;

  NSString *waveformCacheSizeStr = [NSByteCountFormatter stringFromByteCount: [VEWaveformCache sharedCache].cacheSize countStyle: NSByteCountFormatterCountStyleFile];
  NSRect waveformCacheSizeRect = NSMakeRect(kMargin, y, [self rowWidth], kRowHeight);
  NSTextField *waveformCacheSizeLabel = [[NSTextField alloc] initWithFrame: waveformCacheSizeRect];
  [waveformCacheSizeLabel setStringValue: [NSString stringWithFormat: _(@"Waveform cache: %@"), waveformCacheSizeStr]];
  [waveformCacheSizeLabel setEditable: NO];
  [waveformCacheSizeLabel setBordered: NO];
  [waveformCacheSizeLabel setDrawsBackground: NO];
  [waveformCacheSizeLabel setFont: [NSFont systemFontOfSize: 11]];
  [waveformCacheSizeLabel setTextColor: [NSColor secondaryLabelColor]];
  [_contentView addSubview: waveformCacheSizeLabel];
  [waveformCacheSizeLabel release];

  y -= kRowHeight + 4;

  NSRect clearWaveformButtonRect = NSMakeRect(kMargin, y, [self rowWidth], kRowHeight);
  NSButton *clearWaveformCacheButton = [[NSButton alloc] initWithFrame: clearWaveformButtonRect];
  [clearWaveformCacheButton setTitle: _(@"Clear Waveform Cache")];
  [clearWaveformCacheButton setButtonType: NSMomentaryPushButton];
  [clearWaveformCacheButton setTarget: self];
  [clearWaveformCacheButton setAction: @selector(clearWaveformCache:)];
  [clearWaveformCacheButton setFont: [NSFont systemFontOfSize: 11]];
  [_contentView addSubview: clearWaveformCacheButton];
  [clearWaveformCacheButton release];
}

- (void)showMultiSelectUI
{
  CGFloat y = [_contentView bounds].size.height - kMargin;

  y = [self addGroupHeader: _(@"Multi-Select") atY: y];
  y -= kRowHeight + 4;

  NSRect infoRect = NSMakeRect(kMargin, y, [self rowWidth], kRowHeight);
  NSTextField *infoLabel = [[NSTextField alloc] initWithFrame: infoRect];
  [infoLabel setStringValue: [NSString stringWithFormat: _(@"%lu clips selected"), (unsigned long)[_selectedClips count]]];
  [infoLabel setEditable: NO];
  [infoLabel setBordered: NO];
  [infoLabel setDrawsBackground: NO];
  [infoLabel setFont: [NSFont systemFontOfSize: 11]];
  [infoLabel setTextColor: [NSColor secondaryLabelColor]];
  [_contentView addSubview: infoLabel];
  [infoLabel release];

  y -= kRowHeight + 4;
  NSRect setInRect = NSMakeRect(kMargin, y, [self rowWidth], kRowHeight);
  NSButton *setInButton = [[NSButton alloc] initWithFrame: setInRect];
  [setInButton setTitle: _(@"Set In Point")];
  [setInButton setButtonType: NSMomentaryPushButton];
  [setInButton setBezelStyle: NSRoundedBezelStyle];
  [setInButton setTarget: self];
  [setInButton setAction: @selector(setInPointForSelectedClips)];
  [_contentView addSubview: setInButton];
  [setInButton release];

  y -= kRowHeight + 4;
  NSRect setOutRect = NSMakeRect(kMargin, y, [self rowWidth], kRowHeight);
  NSButton *setOutButton = [[NSButton alloc] initWithFrame: setOutRect];
  [setOutButton setTitle: _(@"Set Out Point")];
  [setOutButton setButtonType: NSMomentaryPushButton];
  [setOutButton setBezelStyle: NSRoundedBezelStyle];
  [setOutButton setTarget: self];
  [setOutButton setAction: @selector(setOutPointForSelectedClips)];
  [_contentView addSubview: setOutButton];
  [setOutButton release];

  y -= kRowHeight + 4;
  NSRect matchDurRect = NSMakeRect(kMargin, y, [self rowWidth], kRowHeight);
  NSButton *matchDurButton = [[NSButton alloc] initWithFrame: matchDurRect];
  [matchDurButton setTitle: _(@"Match Duration")];
  [matchDurButton setButtonType: NSMomentaryPushButton];
  [matchDurButton setBezelStyle: NSRoundedBezelStyle];
  [matchDurButton setTarget: self];
  [matchDurButton setAction: @selector(matchDurationForSelectedClips)];
  [_contentView addSubview: matchDurButton];
  [matchDurButton release];

  [_contentView setNeedsDisplay: YES];
}

- (void)defaultImageDurationChanged:(id)sender
{
  if (_document == nil || _document.project == nil)
    return;
  NSSlider *sl = sender;
  double value = [sl doubleValue];
  _document.project.settings.defaultImageDuration = value;
  [_imageDurationField setStringValue: [NSString stringWithFormat: @"%.1fs", value]];
  /* Project settings are not edits of the timeline, so nothing else marks
   * them as work that still has to be saved. */
  [_document setDirty: YES];
}

- (void)proxyModeChanged:(id)sender
{
  if (_document == nil || _document.project == nil)
    return;
  _document.project.settings.proxyMode =
    (VEProxyMode)[sender indexOfSelectedItem];
  [_document setDirty: YES];
}

- (void)clearThumbnailCache:(id)sender
{
  (void)sender;
  [[VEThumbnailCache sharedCache] clearCache];
  [self rebuildContent];
}

- (void)clearWaveformCache:(id)sender
{
  (void)sender;
  [[VEWaveformCache sharedCache] clearCache];
  [self rebuildContent];
}

/* One place picks the new media and swaps it in, through the command
 * stack; the inspector's button only points at it. */
- (void)replaceMedia:(id)sender
{
  if (_currentClip == nil || _currentClip.isTitleClip)
    return;
  [_document.mainWindowController replaceMedia: sender];
}

- (void)addAudioEffect:(id)sender
{
  (void)sender;
  if (_currentClip == nil)
    return;

  NSMenu *menu = [[NSMenu alloc] init];
  NSArray *audioEffects = @[
    @[ _(@"EQ"), @(VEAudioEffectTypeEQ) ],
    @[ _(@"Compressor"), @(VEAudioEffectTypeCompressor) ],
    @[ _(@"Reverb"), @(VEAudioEffectTypeReverb) ],
    @[ _(@"Noise Reduction"), @(VEAudioEffectTypeNoiseReduction) ],
    @[ _(@"Normalize"), @(VEAudioEffectTypeNormalize) ]
  ];
  for (NSArray *effect in audioEffects)
    {
      NSMenuItem *item = (NSMenuItem *)
        [menu addItemWithTitle: effect[0]
                        action: @selector(addAudioEffectOfType:)
                 keyEquivalent: @""];
      [item setTag: [effect[1] integerValue]];
      [item setTarget: self];
    }

  NSView *buttonView = _addAudioEffectButton;
  NSPoint point = NSMakePoint(NSMinX(buttonView.bounds), NSMaxY(buttonView.bounds));
  point = [buttonView convertPoint: point toView: nil];
  NSEvent *event = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown
                                      location: point
                                 modifierFlags: 0
                                     timestamp: 0
                                  windowNumber: buttonView.window.windowNumber
                                       context: nil
                                       eventNumber: 0
                                        clickCount: 1
                                          pressure: 1.0];
  [NSMenu popUpContextMenu: menu withEvent: event forView: buttonView];
  [menu release];
}

- (void)addAudioEffectOfType:(id)sender
{
  if (_currentClip == nil || ![sender isKindOfClass: [NSMenuItem class]])
    return;
  NSMenuItem *item = (NSMenuItem *) sender;
  VEAudioEffectType type = (VEAudioEffectType) item.tag;

  VEAudioEffect *ae = [[VEAudioEffect alloc] init];
  ae.effectType = type;

  switch (type)
    {
      case VEAudioEffectTypeEQ:
        [ae setNumber: 0.0 forParameterNamed: @"gain"];
        break;
      case VEAudioEffectTypeCompressor:
        [ae setNumber: -20.0 forParameterNamed: @"threshold"];
        [ae setNumber: 4.0 forParameterNamed: @"ratio"];
        [ae setNumber: 10.0 forParameterNamed: @"attack"];
        [ae setNumber: 100.0 forParameterNamed: @"release"];
        break;
      case VEAudioEffectTypeReverb:
        [ae setNumber: 0.5 forParameterNamed: @"roomSize"];
        [ae setNumber: 0.5 forParameterNamed: @"damping"];
        [ae setNumber: 0.3 forParameterNamed: @"wetDry"];
        break;
      case VEAudioEffectTypeNoiseReduction:
        [ae setNumber: 0.5 forParameterNamed: @"strength"];
        break;
      case VEAudioEffectTypeNormalize:
        /* Broadcast loudness, the level most material is mastered to. */
        [ae setNumber: -23.0 forParameterNamed: @"target"];
        break;
    }

  [self applyClipChangeNamed: _(@"Add Sound Effect")
                    mutation: ^(VEClip *clip) {
                      VEAudioEffect *added = [ae copy];
                      [clip.audioEffects addObject: added];
                      [added release];
                    }];
  [ae release];
  [_document.timelineController refreshAfterModelChange: self];
}

- (void)addAudioEffectParameterSlidersForEffect:(VEAudioEffect *)effect atIndex:(NSUInteger)index atY:(CGFloat *)y
{
  VEAudioEffectType type = effect.effectType;

  if (type == VEAudioEffectTypeEQ)
    {
      *y -= kRowHeight + 4;
      NSRect labelRect = NSMakeRect(kMargin + 10, *y, kLabelWidth, kRowHeight);
      NSTextField *label = [self makeLabeledField: _(@"Gain:") frame: labelRect];
      [_contentView addSubview: label];

      NSSlider *sl = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth + 10, *y, [self sliderWidth], kRowHeight)];
      sl.minValue = -12.0;
      sl.maxValue = 12.0;
      sl.continuous = YES;
      sl.tag = index;
      [sl setDoubleValue: [effect valueForParameterNamed: @"gain"]];
      [sl setTarget: self];
      [sl setAction: @selector(audioEffectSliderChanged:)];
      [_contentView addSubview: sl];
      [sl release];

      NSTextField *valField = [self makeValueFieldRightOf: sl atY: *y width: kFieldWidth];
      [valField setStringValue: [NSString stringWithFormat: @"%.1f dB", [effect valueForParameterNamed: @"gain"]]];
      [_contentView addSubview: valField];
    }
  else if (type == VEAudioEffectTypeCompressor)
    {
      *y -= kRowHeight + 4;
      NSRect labelRect = NSMakeRect(kMargin + 10, *y, kLabelWidth, kRowHeight);
      NSTextField *label = [self makeLabeledField: _(@"Thresh:") frame: labelRect];
      [_contentView addSubview: label];

      NSSlider *sl = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth + 10, *y, [self sliderWidth], kRowHeight)];
      sl.minValue = -60.0;
      sl.maxValue = 0.0;
      sl.continuous = YES;
      sl.tag = index;
      [sl setDoubleValue: [effect valueForParameterNamed: @"threshold"]];
      [sl setTarget: self];
      [sl setAction: @selector(audioEffectSliderChanged:)];
      [_contentView addSubview: sl];
      [sl release];

      *y -= kRowHeight + 4;
      labelRect = NSMakeRect(kMargin + 10, *y, kLabelWidth, kRowHeight);
      label = [self makeLabeledField: _(@"Ratio:") frame: labelRect];
      [_contentView addSubview: label];

      sl = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth + 10, *y, [self sliderWidth], kRowHeight)];
      sl.minValue = 1.0;
      sl.maxValue = 20.0;
      sl.continuous = YES;
      sl.tag = index + 100;
      [sl setDoubleValue: [effect valueForParameterNamed: @"ratio"]];
      [sl setTarget: self];
      [sl setAction: @selector(audioEffectSliderChanged:)];
      [_contentView addSubview: sl];
      [sl release];
    }
  else if (type == VEAudioEffectTypeReverb)
    {
      *y -= kRowHeight + 4;
      NSRect labelRect = NSMakeRect(kMargin + 10, *y, kLabelWidth, kRowHeight);
      NSTextField *label = [self makeLabeledField: _(@"Room:") frame: labelRect];
      [_contentView addSubview: label];

      NSSlider *sl = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth + 10, *y, [self sliderWidth], kRowHeight)];
      sl.minValue = 0.0;
      sl.maxValue = 1.0;
      sl.continuous = YES;
      sl.tag = index;
      [sl setDoubleValue: [effect valueForParameterNamed: @"roomSize"]];
      [sl setTarget: self];
      [sl setAction: @selector(audioEffectSliderChanged:)];
      [_contentView addSubview: sl];
      [sl release];

      *y -= kRowHeight + 4;
      labelRect = NSMakeRect(kMargin + 10, *y, kLabelWidth, kRowHeight);
      label = [self makeLabeledField: _(@"Wet/Dry:") frame: labelRect];
      [_contentView addSubview: label];

      sl = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth + 10, *y, [self sliderWidth], kRowHeight)];
      sl.minValue = 0.0;
      sl.maxValue = 1.0;
      sl.continuous = YES;
      sl.tag = index + 100;
      [sl setDoubleValue: [effect valueForParameterNamed: @"wetDry"]];
      [sl setTarget: self];
      [sl setAction: @selector(audioEffectSliderChanged:)];
      [_contentView addSubview: sl];
      [sl release];

      NSTextField *valField = [self makeValueFieldRightOf: sl atY: *y width: kFieldWidth];
      [valField setStringValue: [NSString stringWithFormat: @"%.0f%%", [effect valueForParameterNamed: @"wetDry"] * 100.0]];
      [_contentView addSubview: valField];
    }
  else if (type == VEAudioEffectTypeNoiseReduction)
    {
      *y -= kRowHeight + 4;
      NSRect labelRect = NSMakeRect(kMargin + 10, *y, kLabelWidth, kRowHeight);
      NSTextField *label = [self makeLabeledField: _(@"Strength:") frame: labelRect];
      [_contentView addSubview: label];

      NSSlider *sl = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth + 10, *y, [self sliderWidth], kRowHeight)];
      sl.minValue = 0.0;
      sl.maxValue = 1.0;
      sl.continuous = YES;
      sl.tag = index;
      [sl setDoubleValue: [effect valueForParameterNamed: @"strength"]];
      [sl setTarget: self];
      [sl setAction: @selector(audioEffectSliderChanged:)];
      [_contentView addSubview: sl];
      [sl release];

      NSTextField *valField = [self makeValueFieldRightOf: sl atY: *y width: kFieldWidth];
      [valField setStringValue: [NSString stringWithFormat: @"%.0f%%", [effect valueForParameterNamed: @"strength"] * 100.0]];
      [_contentView addSubview: valField];
    }
  else if (type == VEAudioEffectTypeNormalize)
    {
      *y -= kRowHeight + 4;
      NSRect labelRect = NSMakeRect(kMargin + 10, *y, kLabelWidth, kRowHeight);
      NSTextField *label = [self makeLabeledField: _(@"Loudness:") frame: labelRect];
      [_contentView addSubview: label];

      NSSlider *sl = [[NSSlider alloc] initWithFrame:
        NSMakeRect(kMargin + kLabelWidth + 10, *y, [self sliderWidth], kRowHeight)];
      sl.minValue = -40.0;
      sl.maxValue = -6.0;
      sl.continuous = YES;
      sl.tag = index;
      [sl setDoubleValue: [effect valueForParameterNamed: @"target"]];
      [sl setTarget: self];
      [sl setAction: @selector(audioEffectSliderChanged:)];
      [_contentView addSubview: sl];
      [sl release];

      NSTextField *valField = [self makeValueFieldRightOf: sl atY: *y
                                                    width: kFieldWidth];
      [valField setStringValue: [NSString stringWithFormat: @"%.0f LUFS",
                                  [effect valueForParameterNamed: @"target"]]];
      [_contentView addSubview: valField];
    }
}

- (void)audioEffectSliderChanged:(id)sender
{
  if (_currentClip == nil || ![sender isKindOfClass: [NSSlider class]])
    return;
  NSSlider *sl = (NSSlider *) sender;
  NSInteger tag = sl.tag;
  NSUInteger index = (NSUInteger)(tag < 100 ? tag : tag - 100);
  if (index >= [_currentClip.audioEffects count])
    return;

  double value = [sl doubleValue];
  NSString *parameter = nil;
  switch (_currentClip.audioEffects[index].effectType)
    {
      case VEAudioEffectTypeEQ:
        parameter = tag < 100 ? @"gain" : nil;
        break;
      case VEAudioEffectTypeReverb:
        parameter = tag < 100 ? @"roomSize" : @"wetDry";
        break;
      case VEAudioEffectTypeNoiseReduction:
        parameter = tag < 100 ? @"strength" : nil;
        break;
      case VEAudioEffectTypeNormalize:
        parameter = tag < 100 ? @"target" : nil;
        break;
      case VEAudioEffectTypeCompressor:
        parameter = tag < 100 ? nil : @"threshold";
        break;
    }
  if (parameter == nil)
    return;
  [self applyClipChangeNamed: _(@"Change Sound Effect")
               coalescingKey: [NSString stringWithFormat: @"audio-effect-%lu-%@",
                                        (unsigned long)index, parameter]
                    mutation: ^(VEClip *clip) {
                      if (index < [clip.audioEffects count])
                        [clip.audioEffects[index] setNumber: value
                                          forParameterNamed: parameter];
                    }];

  [(VEMLTEngine *)_document.engine
      updateAudioEffectAtIndex: index onClipWithID: _currentClip.uniqueID];
  [_document.viewerController renderAtPosition: [_document.viewerController position]];
}

#pragma mark - Video Effect Actions

- (void)addVideoEffect:(id)sender
{
  (void)sender;
  if (_currentClip == nil)
    return;

  NSMenu *menu = [[NSMenu alloc] init];

  NSMenu *colorMenu = [[NSMenu alloc] initWithTitle: _(@"Color")];
  NSMenu *blurMenu = [[NSMenu alloc] initWithTitle: _(@"Blur")];
  NSMenu *sharpenMenu = [[NSMenu alloc] initWithTitle: _(@"Sharpen")];
  NSMenu *transformMenu = [[NSMenu alloc] initWithTitle: _(@"Transform")];
  NSMenu *looksMenu = [[NSMenu alloc] initWithTitle: _(@"Looks")];

  /* Color Grade leads the Color menu, set off by its own separator, so
   * the one tool capable of real three-way correction is not lost among
   * the single-slider basic adjustments listed after it. */
  VEEffectDefinition *gradeDef = [VEEffectCatalog definitionForEffectID: @"grade"];
  if (gradeDef != nil)
    {
      NSMenuItem *gradeItem = [[NSMenuItem alloc] initWithTitle: _(gradeDef.label)
                                                          action: @selector(addVideoEffectOfType:)
                                                   keyEquivalent: @""];
      gradeItem.target = self;
      gradeItem.representedObject = gradeDef.effectID;
      [colorMenu addItem: gradeItem];
      [colorMenu addItem: [NSMenuItem separatorItem]];
      [gradeItem release];
    }

  for (VEEffectDefinition *def in [VEEffectCatalog allEffects])
    {
      if ([def.effectID isEqualToString: @"grade"])
        continue;
      NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: _(def.label)
                                                    action: @selector(addVideoEffectOfType:)
                                             keyEquivalent: @""];
      item.target = self;
      item.representedObject = def.effectID;

      switch (def.category)
        {
          case VEEffectCategoryColor:
            [colorMenu addItem: item];
            break;
          case VEEffectCategoryBlur:
            [blurMenu addItem: item];
            break;
          case VEEffectCategorySharpen:
            [sharpenMenu addItem: item];
            break;
          case VEEffectCategoryTransform:
            [transformMenu addItem: item];
            break;
          case VEEffectCategoryLook:
            [looksMenu addItem: item];
            break;
          default:
            [colorMenu addItem: item];
            break;
        }
      [item release];
    }

  /* A LUT is loaded once, a look preset applied in one click; a
   * separator keeps the two kinds of "make it look like X" apart. */
  if ([looksMenu numberOfItems] > 0)
    [looksMenu addItem: [NSMenuItem separatorItem]];

  for (VEEffectPreset *preset in [VEEffectCatalog allPresets])
    {
      NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: _(preset.label)
                                                    action: @selector(addVideoEffectOfType:)
                                             keyEquivalent: @""];
      item.target = self;
      item.representedObject = [@"preset:" stringByAppendingString: preset.presetID];
      [looksMenu addItem: item];
      [item release];
    }

  NSMenuItem *colorHeader = [[NSMenuItem alloc] initWithTitle: _(@"Color")
                                                        action: NULL
                                                 keyEquivalent: @""];
  [colorMenu addItem: [NSMenuItem separatorItem]];
  [menu addItem: colorHeader];
  [menu setSubmenu: colorMenu forItem: colorHeader];
  [colorHeader release];

  if ([blurMenu numberOfItems] > 0)
    {
      [blurMenu addItem: [NSMenuItem separatorItem]];
      NSMenuItem *blurHeader = [[NSMenuItem alloc] initWithTitle: _(@"Blur")
                                                         action: NULL
                                                  keyEquivalent: @""];
      [menu addItem: blurHeader];
      [menu setSubmenu: blurMenu forItem: blurHeader];
      [blurHeader release];
    }

  if ([sharpenMenu numberOfItems] > 0)
    {
      [sharpenMenu addItem: [NSMenuItem separatorItem]];
      NSMenuItem *sharpenHeader = [[NSMenuItem alloc] initWithTitle: _(@"Sharpen")
                                                            action: NULL
                                                     keyEquivalent: @""];
      [menu addItem: sharpenHeader];
      [menu setSubmenu: sharpenMenu forItem: sharpenHeader];
      [sharpenHeader release];
    }

  if ([transformMenu numberOfItems] > 0)
    {
      [transformMenu addItem: [NSMenuItem separatorItem]];
      NSMenuItem *transformHeader = [[NSMenuItem alloc] initWithTitle: _(@"Transform")
                                                             action: NULL
                                                      keyEquivalent: @""];
      [menu addItem: transformHeader];
      [menu setSubmenu: transformMenu forItem: transformHeader];
      [transformHeader release];
    }

  [looksMenu addItem: [NSMenuItem separatorItem]];
  NSMenuItem *looksHeader = [[NSMenuItem alloc] initWithTitle: _(@"Looks")
                                                      action: NULL
                                               keyEquivalent: @""];
  [menu addItem: looksHeader];
  [menu setSubmenu: looksMenu forItem: looksHeader];
  [looksHeader release];

  [colorMenu release];
  [blurMenu release];
  [sharpenMenu release];
  [transformMenu release];
  [looksMenu release];

  NSView *buttonView = sender;
  if (![buttonView isKindOfClass: [NSView class]])
    buttonView = _contentView;
  NSPoint point = NSMakePoint(NSMinX(buttonView.bounds), NSMaxY(buttonView.bounds));
  point = [buttonView convertPoint: point toView: nil];
  NSEvent *event = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown
                                      location: point
                                 modifierFlags: 0
                                     timestamp: 0
                                  windowNumber: buttonView.window.windowNumber
                                       context: nil
                                   eventNumber: 0
                                    clickCount: 1
                                      pressure: 1.0];
  [NSMenu popUpContextMenu: menu withEvent: event forView: buttonView];
  [menu release];
}

- (void)addVideoEffectOfType:(id)sender
{
  if (_currentClip == nil || ![sender isKindOfClass: [NSMenuItem class]])
    return;
  NSMenuItem *item = (NSMenuItem *) sender;
  NSString *effectID = item.representedObject;

  if (effectID == nil)
    return;

  if ([effectID hasPrefix: @"preset:"])
    {
      NSString *presetID = [effectID substringFromIndex: 7];
      NSArray<VEEffect *> *presetEffects = [VEEffectCatalog effectsFromPresetID: presetID];
      [self addEffects: presetEffects];
      return;
    }

  [self addEffectWithID: effectID];
}

- (void)addEffectWithID:(NSString *)effectID
{
  if (_currentClip == nil || effectID == nil)
    return;
  VEEffect *e = [VEEffectCatalog freshEffectWithID: effectID];
  if (e != nil)
    [self addEffects: @[ e ]];
}

- (void)addEffects:(NSArray<VEEffect *> *)effects
{
  [self applyClipChangeNamed: _(@"Add Effect")
                    mutation: ^(VEClip *clip) {
                      /* A copy each time, so redo cannot bring back an
                       * effect that was changed since. */
                      for (VEEffect *effect in effects)
                        {
                          VEEffect *added = [effect copy];
                          [clip.effects addObject: added];
                          [added release];
                        }
                    }];
  [_document.timelineController refreshAfterModelChange: self];
}

/* Color Grade gets its own button, not just a spot in the Add Effect
 * menu: it is the one video tool that answers "how do I grade this
 * footage", and a user asking that question should not have to already
 * know it is filed under Color in a generic effects picker to find it. */
- (void)addColorGradeEffect:(id)sender
{
  (void)sender;
  [self addEffectWithID: @"grade"];
}

#pragma mark - Multi-Select Actions

/* One change to every selected clip is one undo step. */
- (void)applyToSelectedClipsNamed:(NSString *)name
                         mutation:(void (^)(VEClip *clip))mutation
{
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  for (VEClip *clip in _selectedClips)
    {
      VEClipStateCommand *part =
        [[VEClipStateCommand alloc]
            initWithTimeline: _document.project.timeline
                      clipID: clip.uniqueID
                        name: name
                    mutation: mutation];
      [parts addObject: [part autorelease]];
    }
  VEGroupCommand *cmd = [[VEGroupCommand alloc] initWithName: name
                                                    commands: parts];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [_document.timelineController refreshAfterModelChange: self];
}

- (void)setInPointForSelectedClips
{
  if ([_selectedClips count] < 2)
    return;
  double inPoint = _selectedClips.firstObject.sourceIn;
  [self applyToSelectedClipsNamed: _(@"Set In Point")
                         mutation: ^(VEClip *clip) {
                           /* A clip that ends before the point would get
                            * no length at all; it stays as it is. */
                           if (inPoint < clip.sourceOut)
                             clip.sourceIn = inPoint;
                         }];
}

- (void)setOutPointForSelectedClips
{
  if ([_selectedClips count] < 2)
    return;
  double outPoint = _selectedClips.firstObject.sourceOut;
  [self applyToSelectedClipsNamed: _(@"Set Out Point")
                         mutation: ^(VEClip *clip) {
                           if (outPoint > clip.sourceIn)
                             clip.sourceOut = outPoint;
                         }];
}

- (void)matchDurationForSelectedClips
{
  [_document.timelineController matchDurationsForSelectedClips];
}

- (void)addSpeedKeyframe:(id)sender
{
  (void)sender;
  if (_currentClip == nil || _currentClip.isTitleClip)
    return;

  double playheadTime = _document.viewerController.position;
  double clipTime = playheadTime - _currentClip.timelineStart;
  clipTime = MAX(0.0, MIN(clipTime, _currentClip.timelineDuration));

  VESpeedKeyframe *skf = [VESpeedKeyframe keyframeWithTime: clipTime speed: _currentClip.speed];
  [self applyClipChangeNamed: _(@"Add Speed Keyframe")
                    mutation: ^(VEClip *clip) {
                      VESpeedKeyframe *added = [skf copy];
                      [clip.speedKeyframes addObject: added];
                      [added release];
                    }];
  [_document.timelineController refreshAfterModelChange: self];
}

- (void)removeSpeedKeyframe:(id)sender
{
  if (_currentClip == nil || ![sender isKindOfClass: [NSButton class]])
    return;
  NSButton *btn = (NSButton *) sender;
  double time = btn.tag / 1000.0;

  [self applyClipChangeNamed: _(@"Remove Speed Keyframe")
                    mutation: ^(VEClip *clip) {
                      VESpeedKeyframe *toRemove = nil;
                      for (VESpeedKeyframe *skf in clip.speedKeyframes)
                        if (fabs(skf.time - time) < 0.001)
                          toRemove = skf;
                      if (toRemove != nil)
                        [clip.speedKeyframes removeObject: toRemove];
                    }];
  [_document.timelineController refreshAfterModelChange: self];
}

- (void)speedKeyframeSpeedChanged:(id)sender
{
  if (_currentClip == nil || ![sender isKindOfClass: [NSTextField class]])
    return;
  NSTextField *tf = (NSTextField *) sender;
  double time = tf.tag / 1000.0;
  double newSpeed = [tf doubleValue];
  newSpeed = MAX(0.1, MIN(newSpeed, 4.0));

  [self applyClipChangeNamed: _(@"Change Speed Keyframe")
                    mutation: ^(VEClip *clip) {
                      for (VESpeedKeyframe *skf in clip.speedKeyframes)
                        if (fabs(skf.time - time) < 0.001)
                          skf.speed = newSpeed;
                    }];
  [_document.timelineController refreshAfterModelChange: self];
}

/* The preset that matches a speed, so the popup shows what is set. */
- (void)selectSpeedPresetForSpeed:(double)speed
{
  NSInteger hundredths = (NSInteger)llround(speed * 100.0);
  if (fabs(speed * 100.0 - hundredths) < 1e-6
      && [_speedPresetPopup indexOfItemWithTag: hundredths] >= 0)
    [_speedPresetPopup selectItemWithTag: hundredths];
  else
    [_speedPresetPopup selectItem: nil];
}

- (void)speedPresetChanged:(id)sender
{
  if (_currentClip == nil)
    return;
  double speed = [[sender selectedItem] tag] / 100.0;

  VESetSpeedCommand *cmd =
    [[VESetSpeedCommand alloc] initWithTimeline: _document.project.timeline
                                         clipID: _currentClip.uniqueID
                                          value: speed];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [_speedSlider setDoubleValue: speed];
  [self showValue: speed inField: _speedField];
  /* A speed change moves every clip behind it on the storyline. */
  [_document.timelineController refreshAfterModelChange: self];
}

/* The style the clip's keys share, read from the first keyed property
 * that has keys; a clip without keys shows straight lines. */
- (NSInteger)keyframeStyleOfClip:(VEClip *)clip
{
  for (VEKeyframes *track in [clip allKeyframeTracks])
    {
      NSArray<NSNumber *> *times = [track keyTimes];
      if ([times count] > 0)
        return [track styleAtTime: [[times firstObject] doubleValue]];
    }
  return VEKeyframeStyleLinear;
}

- (void)keyframeStyleChanged:(id)sender
{
  if (_currentClip == nil)
    return;
  VEKeyframeStyle style = (VEKeyframeStyle) [sender indexOfSelectedItem];
  [self applyClipChangeNamed: _(@"Keyframe Style")
                    mutation: ^(VEClip *clip) {
                      for (VEKeyframes *track in [clip allKeyframeTracks])
                        [track setStyleForAllKeys: style];
                    }];
  /* The animation strings are written when the graph is built. */
  [_document.timelineController refreshAfterModelChange: self];
}

- (void)reverseChanged:(id)sender
{
  if (_currentClip == nil)
    return;
  BOOL reversed = ([sender state] == NSOnState);
  VEClipStateCommand *cmd =
    [[VEClipStateCommand alloc]
        initWithTimeline: _document.project.timeline
                  clipID: _currentClip.uniqueID
                    name: reversed ? _(@"Play Backwards") : _(@"Play Forwards")
                mutation: ^(VEClip *clip) { clip.reversed = reversed; }];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  /* The producer itself changes, so the graph is rebuilt rather than a
   * filter updated. */
  [_document.timelineController refreshAfterModelChange: self];
}

/* Turns a read-only value into one the user can type a timecode into. */
- (void)makeFieldEditable:(NSTextField *)field action:(SEL)action
{
  [field setEditable: YES];
  [field setBordered: YES];
  [field setBezeled: YES];
  [field setDrawsBackground: YES];
  [field setTarget: self];
  [field setAction: action];
}

- (BOOL)clipIsOnMainTrack:(VEClip *)clip
{
  VETrack *track = [_document.project.timeline trackContainingClipID:
                      clip.uniqueID];
  return track != nil && track.kind == VETrackKindMain;
}

/* The typed time, or a negative number when it is not a time at all. */
- (double)timeFromField:(NSTextField *)field
{
  return [VETimecode secondsFromString: [field stringValue]
                                   fps: [self projectFPS]];
}

- (void)startFieldChanged:(id)sender
{
  if (_currentClip == nil || [self clipIsOnMainTrack: _currentClip])
    return;
  double time = [self timeFromField: sender];
  VETrack *track = [_document.project.timeline
                     trackContainingClipID: _currentClip.uniqueID];
  if (time < 0.0 || track == nil)
    {
      /* Nothing is guessed at: the field goes back to what the clip is. */
      [sender setStringValue:
        [VETimecode stringFromSeconds: _currentClip.timelineStart
                                  fps: [self projectFPS]]];
      return;
    }

  VEMoveClipCommand *cmd =
    [[VEMoveClipCommand alloc] initWithTimeline: _document.project.timeline
                                         clipID: _currentClip.uniqueID
                                  toTrackWithID: track.uniqueID
                                         atTime: time];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [_document.timelineController refreshAfterModelChange: self];
}

- (void)durationFieldChanged:(id)sender
{
  if (_currentClip == nil)
    return;
  double duration = [self timeFromField: sender];
  if (duration <= 0.0)
    {
      [sender setStringValue:
        [VETimecode stringFromSeconds: [_currentClip timelineDuration]
                                  fps: [self projectFPS]]];
      return;
    }

  VETrimClipCommand *cmd =
    [[VETrimClipCommand alloc]
        initWithTimeline: _document.project.timeline
                  clipID: _currentClip.uniqueID
                    edge: VETrimEdgeRight
          toBoundaryTime: _currentClip.timelineStart + duration];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [_document.timelineController refreshAfterModelChange: self];
}

- (void)flipHorizontalChanged:(id)sender
{
  if (_currentClip == nil)
    return;
  NSButton *btn = sender;
  BOOL flip = (btn.state == NSOnState);
  [self applyClipChangeNamed: _(@"Flip Horizontally")
                    mutation: ^(VEClip *clip) {
                      clip.flipHorizontal = flip;
                    }];
  [(VEMLTEngine *)_document.engine
      updateFlipHorizontal: flip onClipWithID: _currentClip.uniqueID];
  [_document.viewerController renderAtPosition: [_document.viewerController position]];
}

- (void)flipVerticalChanged:(id)sender
{
  if (_currentClip == nil)
    return;
  NSButton *btn = sender;
  BOOL flip = (btn.state == NSOnState);
  [self applyClipChangeNamed: _(@"Flip Vertically")
                    mutation: ^(VEClip *clip) {
                      clip.flipVertical = flip;
                    }];
  [(VEMLTEngine *)_document.engine
      updateFlipVertical: flip onClipWithID: _currentClip.uniqueID];
  [_document.viewerController renderAtPosition: [_document.viewerController position]];
}

@end
