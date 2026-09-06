/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "InspectorController.h"

#import "VideoDocument.h"
#import "VEProject.h"
#import "VEClip.h"
#import "VEEffect.h"
#import "VEEffectCatalog.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEMLTEngine.h"
#import "VEMediaEngine.h"
#import "ViewerController.h"

static const CGFloat kInspectorWidth = 260.0;
static const CGFloat kRowHeight = 22.0;
static const CGFloat kLabelWidth = 80.0;
static const CGFloat kSliderWidth = 120.0;
static const CGFloat kFieldWidth = 50.0;
static const CGFloat kMargin = 8.0;
static const CGFloat kGroupSpacing = 12.0;

@interface InspectorController ()
- (void)buildInterface;
- (void)rebuildContent;
- (CGFloat)addGroupHeader:(NSString *)title atY:(CGFloat)y;
- (NSTextField *)makeLabeledField:(NSString *)label frame:(NSRect)frame;
- (NSSlider *)makeSliderAtY:(CGFloat)y getter:(SEL)getter setter:(SEL)setter;
- (NSTextField *)makeValueFieldRightOf:(NSSlider *)slider atY:(CGFloat)y width:(CGFloat)width;
- (void)titleTextChanged:(id)sender;
- (void)transitionChanged:(id)sender;
@end

@implementation InspectorController

@synthesize document = _document;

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
  [_panel release];
  [_contentView release];
  [_titleField release];
  [_startField release];
  [_durationField release];
  [_volumeSlider release];
  [_volumeField release];
  [_speedSlider release];
  [_speedField release];
  [_opacitySlider release];
  [_opacityField release];
  [_fadeInSlider release];
  [_fadeInField release];
  [_fadeOutSlider release];
  [_fadeOutField release];
  [_brightnessSlider release];
  [_contrastSlider release];
  [_saturationSlider release];
  [_blurSlider release];
  [_cropLeftSlider release];
  [_cropRightSlider release];
  [_cropTopSlider release];
  [_cropBottomSlider release];
  [_titleTextField release];
  [_titleFontField release];
  [_titleSizeField release];
  [_titleColorField release];
  [_titleBgColorField release];
  [_transitionInPopup release];
  [_transitionOutPopup release];
  [_transitionInDurationField release];
  [_transitionOutDurationField release];
  [super dealloc];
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
  _currentClip = clip;
  _currentEffect = nil;
  [self rebuildContent];
}

- (void)showForEffect:(VEEffect *)effect onClip:(VEClip *)clip
{
  _currentClip = clip;
  _currentEffect = effect;
  [self rebuildContent];
}

- (void)showForTransitionOnClip:(VEClip *)clip edge:(NSInteger)edge
{
  (void)edge;
  _currentClip = clip;
  _currentEffect = nil;
  [self rebuildContent];
}

- (void)clearSelection
{
  _currentClip = nil;
  _currentEffect = nil;
  [self rebuildContent];
}

#pragma mark - Interface building

- (void)buildInterface
{
  _panel = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, kInspectorWidth, 400)];
  [_panel setAutoresizingMask: NSViewHeightSizable];

  _contentView = [[NSView alloc] initWithFrame: [_panel bounds]];
  [_contentView setAutoresizingMask: NSViewHeightSizable | NSViewWidthSizable];
  [_panel addSubview: _contentView];
}

- (void)rebuildContent
{
  for (NSView *sub in [_contentView subviews])
    [sub removeFromSuperview];

  if (_currentClip == nil)
    return;

  CGFloat y = [_contentView bounds].size.height - kMargin;

  y = [self addGroupHeader: @"Clip" atY: y];
  y -= kRowHeight + 4;

  NSRect startFrame = NSMakeRect(kMargin, y, kInspectorWidth - 2 * kMargin, kRowHeight);
  _startField = [self makeLabeledField: @"Start" frame: startFrame];

  [_contentView addSubview: _startField];
  NSString *startStr = [NSString stringWithFormat: @"%.2f", _currentClip.timelineStart];
  [_startField setStringValue: startStr];

  y -= kRowHeight + 4;
  NSRect durFrame = NSMakeRect(kMargin, y, kInspectorWidth - 2 * kMargin, kRowHeight);
  _durationField = [self makeLabeledField: @"Duration" frame: durFrame];
  [_contentView addSubview: _durationField];
  NSString *durStr = [NSString stringWithFormat: @"%.2f", [_currentClip timelineDuration]];
  [_durationField setStringValue: durStr];

  y -= kRowHeight + 4;
  _volumeSlider = [self makeSliderAtY: y getter: @selector(volume) setter: @selector(setVolume:)];
  _volumeField = [self makeValueFieldRightOf: _volumeSlider atY: y width: kFieldWidth];
  [_contentView addSubview: _volumeSlider];
  [_contentView addSubview: _volumeField];
  [_volumeSlider setDoubleValue: _currentClip.volume];

  y -= kRowHeight + 4;
  _speedSlider = [self makeSliderAtY: y getter: @selector(speed) setter: @selector(setSpeed:)];
  _speedSlider.minValue = 0.1;
  _speedSlider.maxValue = 4.0;
  _speedField = [self makeValueFieldRightOf: _speedSlider atY: y width: kFieldWidth];
  [_contentView addSubview: _speedSlider];
  [_contentView addSubview: _speedField];
  [_speedSlider setDoubleValue: _currentClip.speed];

  y -= kRowHeight + 4;
  _opacitySlider = [self makeSliderAtY: y getter: @selector(opacity) setter: @selector(setOpacity:)];
  _opacitySlider.minValue = 0.0;
  _opacitySlider.maxValue = 1.0;
  _opacityField = [self makeValueFieldRightOf: _opacitySlider atY: y width: kFieldWidth];
  [_contentView addSubview: _opacitySlider];
  [_contentView addSubview: _opacityField];
  [_opacitySlider setDoubleValue: _currentClip.opacity];

  y -= kRowHeight + 4;
  _fadeInSlider = [self makeSliderAtY: y getter: NULL setter: NULL];
  _fadeInSlider.minValue = 0.0;
  _fadeInSlider.maxValue = 5.0;
  _fadeInField = [self makeValueFieldRightOf: _fadeInSlider atY: y width: kFieldWidth];
  [_contentView addSubview: _fadeInSlider];
  [_contentView addSubview: _fadeInField];
  [_fadeInSlider setDoubleValue: _currentClip.fadeInSeconds];

  y -= kRowHeight + 4;
  _fadeOutSlider = [self makeSliderAtY: y getter: NULL setter: NULL];
  _fadeOutSlider.minValue = 0.0;
  _fadeOutSlider.maxValue = 5.0;
  _fadeOutField = [self makeValueFieldRightOf: _fadeOutSlider atY: y width: kFieldWidth];
  [_contentView addSubview: _fadeOutSlider];
  [_contentView addSubview: _fadeOutField];
  [_fadeOutSlider setDoubleValue: _currentClip.fadeOutSeconds];

  /* Positioning section for overlay clips (SPEC 11) */
  if ([self clipIsOnOverlayTrack: _currentClip])
    {
      y -= kRowHeight + 4;
      y = [self addGroupHeader: @"Positioning" atY: y];

      y -= kRowHeight + 4;
      NSRect xLabelRect = NSMakeRect(kMargin, y, kLabelWidth, kRowHeight);
      NSTextField *xLabel = [self makeLabeledField: @"X Position" frame: xLabelRect];
      [_contentView addSubview: xLabel];

      _positionXSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth, y, kSliderWidth, kRowHeight)];
      _positionXSlider.minValue = -1.0;
      _positionXSlider.maxValue = 1.0;
      _positionXSlider.continuous = YES;
      _positionXSlider.target = self;
      _positionXSlider.action = @selector(sliderChanged:);
      [_contentView addSubview: _positionXSlider];

      _positionXField = [self makeValueFieldRightOf: _positionXSlider atY: y width: kFieldWidth];
      [_contentView addSubview: _positionXField];
      double posX = _currentClip.positionXKeyframes.isEmpty ? 0.0 : [_currentClip.positionXKeyframes valueAtTime: 0];
      [_positionXSlider setDoubleValue: posX];
      [_positionXField setStringValue: [NSString stringWithFormat: @"%.1f", posX]];

      y -= kRowHeight + 4;
      NSRect yLabelRect = NSMakeRect(kMargin, y, kLabelWidth, kRowHeight);
      NSTextField *yLabel = [self makeLabeledField: @"Y Position" frame: yLabelRect];
      [_contentView addSubview: yLabel];

      _positionYSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(kMargin + kLabelWidth, y, kSliderWidth, kRowHeight)];
      _positionYSlider.minValue = -1.0;
      _positionYSlider.maxValue = 1.0;
      _positionYSlider.continuous = YES;
      _positionYSlider.target = self;
      _positionYSlider.action = @selector(sliderChanged:);
      [_contentView addSubview: _positionYSlider];

      _positionYField = [self makeValueFieldRightOf: _positionYSlider atY: y width: kFieldWidth];
      [_contentView addSubview: _positionYField];
      double posY = _currentClip.positionYKeyframes.isEmpty ? 0.0 : [_currentClip.positionYKeyframes valueAtTime: 0];
      [_positionYSlider setDoubleValue: posY];
      [_positionYField setStringValue: [NSString stringWithFormat: @"%.1f", posY]];
    }

  if (_currentClip.isTitleClip)
    {
      y -= kGroupSpacing;
      y = [self addGroupHeader: @"Title" atY: y];
      y -= kRowHeight + 4;

      NSRect tf = NSMakeRect(kMargin, y, kInspectorWidth - 2 * kMargin, kRowHeight);
      _titleTextField = [self makeLabeledField: @"Text" frame: tf];
      _titleTextField.stringValue = _currentClip.titlePayload[VETitleTextKey] ?: @"";
      [_titleTextField setTarget: self];
      [_titleTextField setAction: @selector(titleTextChanged:)];
      [_contentView addSubview: _titleTextField];
    }
  else
    {
      BOOL hasVideoEffects = [_currentClip.effects count] > 0;

      y -= kGroupSpacing;
      y = [self addGroupHeader: @"Effects" atY: y];

      if (!hasVideoEffects)
        {
          y -= kRowHeight + 4;
          NSRect labelRect = NSMakeRect(kMargin, y, kInspectorWidth - 2 * kMargin, kRowHeight);
          NSTextField *lbl = [[NSTextField alloc] initWithFrame: labelRect];
          [lbl setStringValue: @"No effects applied"];
          [lbl setEditable: NO];
          [lbl setBordered: NO];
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
              NSRect efLabelRect = NSMakeRect(kMargin, y, kInspectorWidth - 2 * kMargin, kRowHeight);
              NSTextField *efLabel = [[NSTextField alloc] initWithFrame: efLabelRect];
              NSString *effectName = [VEEffectCatalog humanLabelForEffectID: effect.effectID];
              [efLabel setStringValue: effectName ?: effect.effectID];
              [efLabel setEditable: NO];
              [efLabel setBordered: NO];
              [efLabel setFont: [NSFont boldSystemFontOfSize: 11]];
              [_contentView addSubview: efLabel];
              [efLabel release];

              NSArray *paramNames = nil;
              VEEffectDefinition *def = [VEEffectCatalog definitionForEffectID: effect.effectID];
              if (def != nil)
                {
                  NSMutableArray *names = [NSMutableArray array];
                  for (VEEffectParameterSpec *spec in def.parameters)
                    [names addObject: spec.name];
                  paramNames = names;
                }
              for (NSString *pname in paramNames)
                {
                  y -= kRowHeight + 4;
                  double val = [effect valueForParameterNamed: pname];
                  NSSlider *sl = [self makeSliderAtY: y getter: NULL setter: NULL];
                  sl.tag = i;
                  [sl setTarget: self];
                  [sl setAction: @selector(effectSliderChanged:)];
                  sl.minValue = 0.0;
                  sl.maxValue = 2.0;
                  [sl setDoubleValue: val];
                  [_contentView addSubview: sl];
                }
            }
        }
    }

  y -= kGroupSpacing;
  y = [self addGroupHeader: @"Transitions" atY: y];

  y -= kRowHeight + 4;
  _transitionInPopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(kMargin, y, 120, 20)
                                                 pullsDown: NO];
  [_transitionInPopup addItemsWithTitles: @[ @"None", @"Dissolve", @"Fade to Black",
                                             @"Fade to White" ]];
  [_transitionInPopup setTarget: self];
  [_transitionInPopup setAction: @selector(transitionChanged:)];
  [_contentView addSubview: _transitionInPopup];

  if (_currentClip.transitionIn != nil)
    {
      NSString *tid = _currentClip.transitionIn.transitionID;
      if ([tid isEqualToString: VETransitionDissolve])
        [_transitionInPopup selectItemWithTitle: @"Dissolve"];
      else if ([tid isEqualToString: VETransitionFadeToBlack])
        [_transitionInPopup selectItemWithTitle: @"Fade to Black"];
      else if ([tid isEqualToString: VETransitionFadeToWhite])
        [_transitionInPopup selectItemWithTitle: @"Fade to White"];
    }

  y -= kRowHeight + 4;
  _transitionOutPopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(kMargin, y, 120, 20)
                                                  pullsDown: NO];
  [_transitionOutPopup addItemsWithTitles: @[ @"None", @"Dissolve", @"Fade to Black",
                                              @"Fade to White" ]];
  [_transitionOutPopup setTarget: self];
  [_transitionOutPopup setAction: @selector(transitionChanged:)];
  [_contentView addSubview: _transitionOutPopup];

  if (_currentClip.transitionOut != nil)
    {
      NSString *tid = _currentClip.transitionOut.transitionID;
      if ([tid isEqualToString: VETransitionDissolve])
        [_transitionOutPopup selectItemWithTitle: @"Dissolve"];
      else if ([tid isEqualToString: VETransitionFadeToBlack])
        [_transitionOutPopup selectItemWithTitle: @"Fade to Black"];
      else if ([tid isEqualToString: VETransitionFadeToWhite])
        [_transitionOutPopup selectItemWithTitle: @"Fade to White"];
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
                                                               kSliderWidth, kRowHeight)];
  [sl setMinValue: 0.0];
  [sl setMaxValue: 1.0];
  [sl setContinuous: YES];
  [sl setTarget: self];
  [sl setAction: @selector(sliderChanged:)];
  return sl;
}

- (NSTextField *)makeValueFieldRightOf:(NSSlider *)slider atY:(CGFloat)y width:(CGFloat)width
{
  CGFloat x = NSMaxX(slider.frame) + 4;
  NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(x, y, width, kRowHeight)];
  [field setEditable: NO];
  [field setBordered: YES];
  [field setFont: [NSFont systemFontOfSize: 11]];
  return field;
}

- (CGFloat)addGroupHeader:(NSString *)title atY:(CGFloat)y
{
  NSRect hRect = NSMakeRect(kMargin, y - 16, kInspectorWidth - 2 * kMargin, 16);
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

  NSRect lineRect = NSMakeRect(kMargin, y - 20, kInspectorWidth - 2 * kMargin, 1);
  NSView *line = [[NSView alloc] initWithFrame: lineRect];
  [[NSColor colorWithCalibratedWhite: 0.7 alpha: 1.0] setFill];
  NSRectFill(lineRect);
  [_contentView addSubview: line];
  [line release];

  return y - 24;
}

#pragma mark - Actions

- (void)sliderChanged:(id)sender
{
  if (_currentClip == nil)
    return;
  NSSlider *sl = sender;
  double value = [sl doubleValue];

  if (sl == _volumeSlider)
    {
      _currentClip.volume = value;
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
  else if (sl == _speedSlider)
    {
      _currentClip.speed = value;
      VECommandStack *stack = _document.commandStack;
      VESetSpeedCommand *cmd =
        [[VESetSpeedCommand alloc] initWithTimeline: _document.project.timeline
                                            clipID: _currentClip.uniqueID
                                             value: value];
      [stack executeCommand: cmd];
      [cmd release];
      [(VEMLTEngine *)_document.engine
          updateSpeed: value onClipWithID: _currentClip.uniqueID];
    }
  else if (sl == _opacitySlider)
    {
      _currentClip.opacity = value;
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
  else if (sl == _fadeInSlider)
    {
      _currentClip.fadeInSeconds = value;
      [(VEMLTEngine *)_document.engine
          updateFadeIn: value onClipWithID: _currentClip.uniqueID];
    }
  else if (sl == _fadeOutSlider)
    {
      _currentClip.fadeOutSeconds = value;
      [(VEMLTEngine *)_document.engine
          updateFadeOut: value onClipWithID: _currentClip.uniqueID];
    }
  else if (sl == _positionXSlider)
    {
      [_currentClip.positionXKeyframes setValue: value atTime: 0];
      [_positionXField setStringValue: [NSString stringWithFormat: @"%.1f", value]];
      [_document.viewerController renderAtPosition: [_document.viewerController position]];
    }
  else if (sl == _positionYSlider)
    {
      [_currentClip.positionYKeyframes setValue: value atTime: 0];
      [_positionYField setStringValue: [NSString stringWithFormat: @"%.1f", value]];
      [_document.viewerController renderAtPosition: [_document.viewerController position]];
    }
  [_document.viewerController renderAtPosition: [_document.viewerController position]];
}

- (void)effectSliderChanged:(id)sender
{
  if (_currentClip == nil || ![sender isKindOfClass: [NSSlider class]])
    return;
  NSSlider *sl = (NSSlider *) sender;
  NSUInteger idx = (NSUInteger) sl.tag;
  if (idx >= [_currentClip.effects count])
    return;

  VEEffect *effect = _currentClip.effects[idx];
  NSArray *paramNames = nil;
  VEEffectDefinition *def = [VEEffectCatalog definitionForEffectID: effect.effectID];
  if (def != nil)
    {
      NSMutableArray *names = [NSMutableArray array];
      for (VEEffectParameterSpec *spec in def.parameters)
        [names addObject: spec.name];
      paramNames = names;
    }
  if (paramNames != nil && sl.tag < (NSInteger)[paramNames count])
    {
      NSString *pname = paramNames[sl.tag];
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

- (void)transitionChanged:(id)sender
{
  if (_currentClip == nil)
    return;

  NSPopUpButton *popup = sender;
  NSString *title = popup.titleOfSelectedItem;
  VETransitionEdge edge = (popup == _transitionInPopup)
    ? VETransitionEdgeIn : VETransitionEdgeOut;

  VECommandStack *stack = _document.commandStack;

  if ([title isEqualToString: @"None"])
    {
      if (edge == VETransitionEdgeIn && _currentClip.transitionIn != nil)
        {
          VERemoveTransitionCommand *cmd =
            [[VERemoveTransitionCommand alloc] initWithTimeline: _document.project.timeline
                                                       clipID: _currentClip.uniqueID
                                                         edge: VETransitionEdgeIn];
          [stack executeCommand: cmd];
          [cmd release];
        }
      else if (edge == VETransitionEdgeOut && _currentClip.transitionOut != nil)
        {
          VERemoveTransitionCommand *cmd =
            [[VERemoveTransitionCommand alloc] initWithTimeline: _document.project.timeline
                                                       clipID: _currentClip.uniqueID
                                                         edge: VETransitionEdgeOut];
          [stack executeCommand: cmd];
          [cmd release];
        }
    }
  else
    {
      NSString *transitionID = VETransitionCut;
      double duration = 0.5;
      if ([title isEqualToString: @"Dissolve"])
        transitionID = VETransitionDissolve;
      else if ([title isEqualToString: @"Fade to Black"])
        transitionID = VETransitionFadeToBlack;
      else if ([title isEqualToString: @"Fade to White"])
        transitionID = VETransitionFadeToWhite;

      VEAddTransitionCommand *cmd =
        [[VEAddTransitionCommand alloc] initWithTimeline: _document.project.timeline
                                                clipID: _currentClip.uniqueID
                                                  edge: edge
                                        transitionType: transitionID
                                       durationSeconds: duration];
      [stack executeCommand: cmd];
      [cmd release];
    }
}

@end
