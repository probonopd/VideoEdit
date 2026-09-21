/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TitlePanel.h"

#import "VEClip.h"
#import "VEViewerFrameView.h"
#import "VEAutoMotionPreset.h"
#import "VETitleTemplate.h"
#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"
#import "VETitleRenderer.h"

@interface TitlePanel () <NSWindowDelegate, NSTextFieldDelegate>

@property (nonatomic, retain) NSWindow *panel;
@property (nonatomic, retain) NSTextField *textField;
@property (nonatomic, retain) NSButton *fontButton;
@property (nonatomic, retain) NSColorWell *textColorWell;
@property (nonatomic, retain) NSColorWell *bgColorWell;
@property (nonatomic, retain) NSButton *backgroundToggle;
@property (nonatomic, retain) NSSlider *positionXSlider;
@property (nonatomic, retain) NSSlider *positionYSlider;
@property (nonatomic, retain) NSTextField *positionLabel;
@property (nonatomic, retain) NSSlider *fadeInSlider;
@property (nonatomic, retain) NSSlider *fadeOutSlider;
@property (nonatomic, retain) NSTextField *fadeInLabel;
@property (nonatomic, retain) NSTextField *fadeOutLabel;
@property (nonatomic, retain) NSView *previewContainer;
@property (nonatomic, retain) VEViewerFrameView *previewView;
@property (nonatomic, retain) NSButton *doneButton;
@property (nonatomic, retain) NSButton *cancelButton;

@property (nonatomic, retain) NSFont *selectedFont;
@property (nonatomic, retain) NSColor *selectedTextColor;
@property (nonatomic, retain) NSColor *selectedBgColor;
@property (nonatomic, retain) NSArray<VETitleTemplate *> *templates;
@property (nonatomic, retain) NSPopUpButton *stylePopup;
@property (nonatomic, retain) NSPopUpButton *motionPopup;
@property (nonatomic, assign) VEAutoMotionPreset selectedMotionPreset;
@property (nonatomic, assign) CGFloat selectedBgAlpha;
@property (nonatomic, assign) double selectedAnimationDuration;
@property (nonatomic, copy) NSString *selectedAlignment;

@end

/* The style a new title starts from. */
static NSString * const kDefaultStyleID = @"centered-title";

@implementation TitlePanel

+ (instancetype)sharedPanel
{
  static TitlePanel *shared = nil;
  if (shared == nil)
    shared = [[TitlePanel alloc] init];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _templates = [[VETitleTemplate allTemplates] retain];
      _selectedFont = [[NSFont systemFontOfSize: 48] retain];
      _selectedTextColor = [[NSColor whiteColor] retain];
      _selectedBgColor = [[NSColor blackColor] retain];
      _selectedBgAlpha = 1.0;
      _selectedAnimationDuration = 0.0;
    }
  return self;
}

- (void)dealloc
{
  [_panel release];
  [_textField release];
  [_fontButton release];
  [_textColorWell release];
  [_bgColorWell release];
  [_backgroundToggle release];
  [_positionXSlider release];
  [_positionYSlider release];
  [_positionLabel release];
  [_fadeInSlider release];
  [_fadeOutSlider release];
  [_fadeInLabel release];
  [_fadeOutLabel release];
  [_previewContainer release];
  [_previewView release];
  [_doneButton release];
  [_cancelButton release];
  [_selectedFont release];
  [_selectedTextColor release];
  [_selectedBgColor release];
  [_templates release];
  [_stylePopup release];
  [_motionPopup release];
  [_selectedAlignment release];
  [super dealloc];
}

#pragma mark - Public API

- (void)showTitlePanel
{
  [self showTitlePanelForClip: nil];
}

- (void)showTitlePanelForClip:(VEClip *)clip
{
  _editingClip = clip;

  if (_panel == nil)
    [self buildPanel];

  [self loadClipIntoUI: clip];

  [_panel center];
  [_panel makeKeyAndOrderFront: nil];
}

#pragma mark - UI Loading

- (void)loadClipIntoUI:(VEClip *)clip
{
  if (clip != nil && clip.titlePayload != nil)
    {
      NSDictionary *payload = clip.titlePayload;

      [_textField setStringValue: payload[VETitleTextKey] ?: @""];

      NSString *fontName = payload[VETitleFontNameKey] ?: @"Helvetica";
      CGFloat fontSize = [payload[VETitleFontSizeKey] floatValue] ?: 48;
      [_selectedFont release];
      _selectedFont = [[NSFont fontWithName: fontName size: fontSize] retain];
      if (_selectedFont == nil)
        _selectedFont = [[NSFont systemFontOfSize: fontSize] retain];
      [self updateFontButtonTitle];

      NSString *textHex = payload[VETitleColorHexKey] ?: @"#FFFFFF";
      [_selectedTextColor release];
      _selectedTextColor = [[self colorFromHexString: textHex] retain];
      [_textColorWell setColor: _selectedTextColor];

      NSString *bgHex = payload[VETitleBackgroundColorHexKey] ?: @"#000000";
      [_selectedBgColor release];
      _selectedBgColor = [[self colorFromHexString: bgHex] retain];
      [_bgColorWell setColor: _selectedBgColor];

      _selectedBgAlpha = [payload[VETitleBackgroundAlphaKey] floatValue] ?: 1.0;
      _selectedAnimationDuration = [payload[VETitleAnimationDurationKey] doubleValue];
      self.selectedAlignment = payload[VETitleAlignmentKey] ?: @"center";

      [_backgroundToggle setState: payload[VETitleBackgroundColorHexKey] != nil ? NSOnState : NSOffState];

      NSNumber *placeX = payload[VETitlePositionXKey];
      NSNumber *placeY = payload[VETitlePositionYKey];
      [_positionXSlider setDoubleValue:
        placeX != nil ? [placeX doubleValue] : 0.5];
      [_positionYSlider setDoubleValue:
        placeY != nil ? [placeY doubleValue] : 0.5];
      [self updatePositionLabel];

      [_fadeInSlider setDoubleValue: [payload[VETitleFadeInSecondsKey] doubleValue]];
      [_fadeOutSlider setDoubleValue: [payload[VETitleFadeOutSecondsKey] doubleValue]];

      _selectedMotionPreset = clip.autoMotionPreset;
    }
  else
    {
      [_textField setStringValue: @"Title Text"];
      VETitleTemplate *style = [VETitleTemplate templateWithID: kDefaultStyleID];
      if (style == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"Title style %@ is missing", kDefaultStyleID];
      [_stylePopup selectItemWithTitle: style.name];
      [self applyStyle: style];
      _selectedMotionPreset = VEAutoMotionPresetNone;
    }

  switch (_selectedMotionPreset)
    {
      case VEAutoMotionPresetSlowZoomIn:
        [_motionPopup selectItemWithTitle: VEAutoMotionPresetGetTitle(VEAutoMotionPresetSlowZoomIn)];
        break;
      case VEAutoMotionPresetSlowZoomOut:
        [_motionPopup selectItemWithTitle: VEAutoMotionPresetGetTitle(VEAutoMotionPresetSlowZoomOut)];
        break;
      case VEAutoMotionPresetPanLeft:
        [_motionPopup selectItemWithTitle: VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanLeft)];
        break;
      case VEAutoMotionPresetPanRight:
        [_motionPopup selectItemWithTitle: VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanRight)];
        break;
      case VEAutoMotionPresetPanAndZoom:
        [_motionPopup selectItemWithTitle: VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanAndZoom)];
        break;
      default:
        [_motionPopup selectItemWithTitle: VEAutoMotionPresetGetTitle(VEAutoMotionPresetNone)];
        break;
    }

  [self updatePreview];
}

#pragma mark - Panel Building

- (void)buildPanel
{
  /* The preview sits beside the form at 16:9, the default project
   * format, large enough to judge the title's placement. */
  const CGFloat previewWidth = 400;
  const CGFloat previewHeight = 225;
  const CGFloat fieldWidth = 240;
  const CGFloat sliderWidth = 180;
  const CGFloat valueWidth = 40;
  const CGFloat colorWellWidth = 44;

  CGFloat labelWidth = [VEDialogLayout widthOfLabels: @[
    @"Style:", @"Text:", @"Font:", @"Text Color:", @"Background:",
    @"Fade In:", @"Fade Out:", @"Motion:"]];
  CGFloat formWidth = labelWidth + METRICS_SPACE_8 + fieldWidth;
  CGFloat contentWidth = METRICS_CONTENT_SIDE_MARGIN + formWidth + METRICS_SPACE_20
                         + previewWidth + METRICS_CONTENT_SIDE_MARGIN;

  _panel = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, contentWidth, previewHeight)
                                       styleMask: (NSTitledWindowMask
                                                  | NSClosableWindowMask
                                                  | NSMiniaturizableWindowMask)
                                         backing: NSBackingStoreBuffered
                                           defer: NO];
  [_panel setTitle: @"Title Editor"];
  [_panel setDelegate: self];
  [_panel setReleasedWhenClosed: NO];

  NSView *content = _panel.contentView;
  VEDialogLayout *layout = [[VEDialogLayout alloc] initWithView: content
                                                            left: METRICS_CONTENT_SIDE_MARGIN
                                                      labelWidth: labelWidth];

  NSMutableArray *templateNames = [NSMutableArray array];
  for (VETitleTemplate *tmpl in _templates)
    [templateNames addObject: tmpl.name];

  _stylePopup = [[VEDialogLayout popUpButtonWithItems: templateNames
                                                width: fieldWidth] retain];
  [_stylePopup setTarget: self];
  [_stylePopup setAction: @selector(styleChanged:)];
  [layout addRowWithLabel: @"Style:" controls: @[_stylePopup]];

  _textField = [[VEDialogLayout textFieldWithWidth: fieldWidth] retain];
  [_textField setPlaceholderString: @"Enter title text"];
  [_textField setTarget: self];
  [_textField setAction: @selector(textDidChange:)];
  [_textField setDelegate: self];
  [layout addRowWithLabel: @"Text:" controls: @[_textField]];

  _fontButton = [[VEDialogLayout pushButtonWithTitle: @"Helvetica 48"
                                              target: self
                                              action: @selector(showFontPanel:)] retain];
  /* The title names the chosen font and changes; a fixed width keeps the
   * row stable. */
  [_fontButton setFrameSize: NSMakeSize(fieldWidth, NSHeight([_fontButton frame]))];
  [layout addRowWithLabel: @"Font:" controls: @[_fontButton]];

  [layout beginGroup];
  _textColorWell = [[NSColorWell alloc] initWithFrame:
    NSMakeRect(0, 0, colorWellWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [_textColorWell setColor: [NSColor whiteColor]];
  [_textColorWell setTarget: self];
  [_textColorWell setAction: @selector(textColorDidChange:)];
  [layout addRowWithLabel: @"Text Color:" controls: @[_textColorWell]];

  _bgColorWell = [[NSColorWell alloc] initWithFrame:
    NSMakeRect(0, 0, colorWellWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [_bgColorWell setColor: [NSColor blackColor]];
  [_bgColorWell setTarget: self];
  [_bgColorWell setAction: @selector(bgColorDidChange:)];
  _backgroundToggle = [[VEDialogLayout checkboxWithTitle: @"Show Background"
                                                  target: self
                                                  action: @selector(backgroundToggleChanged:)] retain];
  [_backgroundToggle setState: NSOnState];
  [layout addRowWithLabel: @"Background:"
                 controls: @[_bgColorWell, _backgroundToggle]];

  /* Where in the frame the title sits, as fractions from the left and
   * from the top; the style decides where it starts (SPEC 15). */
  [layout beginGroup];
  _positionXSlider = [[VEDialogLayout sliderWithWidth: sliderWidth
                                             minValue: 0.0
                                             maxValue: 1.0] retain];
  [_positionXSlider setDoubleValue: 0.5];
  [_positionXSlider setTarget: self];
  [_positionXSlider setAction: @selector(positionChanged:)];
  _positionYSlider = [[VEDialogLayout sliderWithWidth: sliderWidth
                                             minValue: 0.0
                                             maxValue: 1.0] retain];
  [_positionYSlider setDoubleValue: 0.5];
  [_positionYSlider setTarget: self];
  [_positionYSlider setAction: @selector(positionChanged:)];
  _positionLabel = [[VEDialogLayout valueLabelWithString: @"50% / 50%"
                                                   width: valueWidth * 2.0]
                     retain];
  [layout addRowWithLabel: @"Across:" controls: @[_positionXSlider]];
  [layout addRowWithLabel: @"Down:"
                 controls: @[_positionYSlider, _positionLabel]];

  [layout beginGroup];
  _fadeInSlider = [[VEDialogLayout sliderWithWidth: sliderWidth
                                          minValue: 0.0
                                          maxValue: 3.0] retain];
  [_fadeInSlider setDoubleValue: 0.5];
  [_fadeInSlider setTarget: self];
  [_fadeInSlider setAction: @selector(fadeInChanged:)];
  _fadeInLabel = [[VEDialogLayout valueLabelWithString: @"0.5s"
                                                 width: valueWidth] retain];
  [layout addRowWithLabel: @"Fade In:" controls: @[_fadeInSlider, _fadeInLabel]];

  _fadeOutSlider = [[VEDialogLayout sliderWithWidth: sliderWidth
                                           minValue: 0.0
                                           maxValue: 3.0] retain];
  [_fadeOutSlider setDoubleValue: 0.5];
  [_fadeOutSlider setTarget: self];
  [_fadeOutSlider setAction: @selector(fadeOutChanged:)];
  _fadeOutLabel = [[VEDialogLayout valueLabelWithString: @"0.5s"
                                                  width: valueWidth] retain];
  [layout addRowWithLabel: @"Fade Out:" controls: @[_fadeOutSlider, _fadeOutLabel]];

  _motionPopup = [[VEDialogLayout popUpButtonWithItems: @[
    VEAutoMotionPresetGetTitle(VEAutoMotionPresetNone),
    VEAutoMotionPresetGetTitle(VEAutoMotionPresetSlowZoomIn),
    VEAutoMotionPresetGetTitle(VEAutoMotionPresetSlowZoomOut),
    VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanLeft),
    VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanRight),
    VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanAndZoom)
  ] width: fieldWidth] retain];
  [_motionPopup setTarget: self];
  [_motionPopup setAction: @selector(motionChanged:)];
  [layout addRowWithLabel: @"Motion:" controls: @[_motionPopup]];

  _previewContainer = [[NSView alloc] initWithFrame:
    NSMakeRect(0, 0, previewWidth, previewHeight)];
  [content addSubview: _previewContainer];

  _previewView = [[VEViewerFrameView alloc] initWithFrame: [_previewContainer bounds]];
  [_previewView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [_previewContainer addSubview: _previewView];

  _cancelButton = [[VEDialogLayout pushButtonWithTitle: @"Cancel"
                                                target: self
                                                action: @selector(cancelAction:)] retain];
  [_cancelButton setKeyEquivalent: @"\e"];
  _doneButton = [[VEDialogLayout pushButtonWithTitle: @"Done"
                                              target: self
                                              action: @selector(doneAction:)] retain];
  [_doneButton setKeyEquivalent: @"\r"];

  layout.minimumHeight = previewHeight;
  CGFloat contentHeight = [layout finishInWindow: _panel
                                         buttons: @[_doneButton, _cancelButton]];
  [layout release];

  [_previewContainer setFrameOrigin:
    NSMakePoint(contentWidth - METRICS_CONTENT_SIDE_MARGIN - previewWidth,
                contentHeight - METRICS_CONTENT_TOP_MARGIN - previewHeight)];
}

#pragma mark - Actions

- (void)showFontPanel:(id)sender
{
  (void)sender;
  NSFontManager *fm = [NSFontManager sharedFontManager];
  [fm setAction: @selector(changeTitleFont:)];
  [fm setSelectedFont: _selectedFont isMultiple: NO];
  NSFontPanel *fontPanel = [NSFontPanel sharedFontPanel];
  [fontPanel setPanelFont: _selectedFont isMultiple: NO];
  [fontPanel orderFront: nil];
}

/* The font window sends its action along the responder chain. Under the
 * usual changeFont: the text field's editor would take it for its own text,
 * so while this window is in front the action is one only this panel
 * answers (it is the window's delegate, so the chain reaches it). */
- (void)windowDidBecomeMain:(NSNotification *)notification
{
  (void)notification;
  [[NSFontManager sharedFontManager] setAction: @selector(changeTitleFont:)];
}

- (void)windowDidResignMain:(NSNotification *)notification
{
  (void)notification;
  [[NSFontManager sharedFontManager] setAction: @selector(changeFont:)];
}

- (void)changeTitleFont:(id)sender
{
  NSFontManager *fm = sender;
  NSFont *oldFont = _selectedFont;
  _selectedFont = [[fm convertFont: oldFont] retain];
  [oldFont release];
  [self updateFontButtonTitle];
  [self updatePreview];
}

- (void)updateFontButtonTitle
{
  NSFont *font = _selectedFont;
  NSString *fontName = font.fontName ?: @"Helvetica";
  CGFloat fontSize = font.pointSize ?: 48;
  NSString *title = [NSString stringWithFormat: @"%@ %.0f", fontName, fontSize];
  [_fontButton setTitle: title];
}

- (void)styleChanged:(id)sender
{
  NSInteger idx = [sender indexOfSelectedItem];
  if (idx < 0 || idx >= (NSInteger)[_templates count])
    return;
  [self applyStyle: _templates[idx]];
  [self updatePreview];
}

/* Style sizes are pixels of a 1080-line frame, so a style looks the same
 * on every project format. */
- (CGFloat)frameSizeForStyleSize:(CGFloat)styleSize
{
  return round(styleSize * _frameSize.height / 1080.0);
}

- (void)applyStyle:(VETitleTemplate *)tmpl
{
  CGFloat size = [self frameSizeForStyleSize: tmpl.fontSize];
  [_selectedFont release];
  _selectedFont = [[NSFont fontWithName: tmpl.fontName size: size] retain];
  if (_selectedFont == nil)
    _selectedFont = [[NSFont boldSystemFontOfSize: size] retain];
  [self updateFontButtonTitle];

  [_selectedTextColor release];
  _selectedTextColor = [[self colorFromHexString: tmpl.textColorHex] retain];
  [_textColorWell setColor: _selectedTextColor];

  [_selectedBgColor release];
  _selectedBgColor = [[self colorFromHexString: tmpl.backgroundColorHex] retain];
  [_bgColorWell setColor: _selectedBgColor];

  _selectedBgAlpha = tmpl.backgroundAlpha;
  _selectedAnimationDuration = tmpl.animationDuration;
  self.selectedAlignment = tmpl.alignment ?: @"center";

  [_backgroundToggle setState: tmpl.hasBackground ? NSOnState : NSOffState];

  [_fadeInSlider setDoubleValue: tmpl.fadeIn];
  [_fadeOutSlider setDoubleValue: tmpl.fadeOut];
  [_fadeInLabel setStringValue: [NSString stringWithFormat: @"%.1fs", tmpl.fadeIn]];
  [_fadeOutLabel setStringValue: [NSString stringWithFormat: @"%.1fs", tmpl.fadeOut]];
}

- (void)textDidChange:(id)sender
{
  (void)sender;
  [self updatePreview];
}

/* The preview follows every keystroke, not only Return. */
- (void)controlTextDidChange:(NSNotification *)notification
{
  (void)notification;
  [self updatePreview];
}

- (void)textColorDidChange:(id)sender
{
  _selectedTextColor = [[sender color] retain];
  [self updatePreview];
}

- (void)bgColorDidChange:(id)sender
{
  _selectedBgColor = [[sender color] retain];
  [self updatePreview];
}

- (void)backgroundToggleChanged:(id)sender
{
  (void)sender;
  [self updatePreview];
}

- (void)positionChanged:(id)sender
{
  (void)sender;
  [self updatePositionLabel];
  [self updatePreview];
}

- (void)updatePositionLabel
{
  [_positionLabel setStringValue:
    [NSString stringWithFormat: @"%.0f%% / %.0f%%",
              [_positionXSlider doubleValue] * 100.0,
              [_positionYSlider doubleValue] * 100.0]];
}

- (void)fadeInChanged:(id)sender
{
  double value = [(NSSlider *)sender doubleValue];
  [_fadeInLabel setStringValue: [NSString stringWithFormat: @"%.1fs", value]];
  [self updatePreview];
}

- (void)fadeOutChanged:(id)sender
{
  double value = [(NSSlider *)sender doubleValue];
  [_fadeOutLabel setStringValue: [NSString stringWithFormat: @"%.1fs", value]];
  [self updatePreview];
}

- (void)motionChanged:(id)sender
{
  NSPopUpButton *popup = sender;
  NSString *title = popup.titleOfSelectedItem;

  if ([title isEqualToString: VEAutoMotionPresetGetTitle(VEAutoMotionPresetSlowZoomIn)])
    _selectedMotionPreset = VEAutoMotionPresetSlowZoomIn;
  else if ([title isEqualToString: VEAutoMotionPresetGetTitle(VEAutoMotionPresetSlowZoomOut)])
    _selectedMotionPreset = VEAutoMotionPresetSlowZoomOut;
  else if ([title isEqualToString: VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanLeft)])
    _selectedMotionPreset = VEAutoMotionPresetPanLeft;
  else if ([title isEqualToString: VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanRight)])
    _selectedMotionPreset = VEAutoMotionPresetPanRight;
  else if ([title isEqualToString: VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanAndZoom)])
    _selectedMotionPreset = VEAutoMotionPresetPanAndZoom;
  else
    _selectedMotionPreset = VEAutoMotionPresetNone;

  [self updatePreview];
}

- (void)cancelAction:(id)sender
{
  (void)sender;
  [_panel close];
}

- (void)doneAction:(id)sender
{
  (void)sender;
  if (_editingClip != nil)
    {
      if ([_delegate respondsToSelector:
             @selector(titlePanelDidUpdateTitleClip:withPayload:motion:)])
        [_delegate titlePanelDidUpdateTitleClip: _editingClip
                                    withPayload: [self currentPayload]
                                         motion: _selectedMotionPreset];
    }
  else
    {
      VEClip *clip = [self createOrUpdateClip];
      if (clip != nil
          && [_delegate respondsToSelector:
                @selector(titlePanelDidCreateTitleClip:)])
        [_delegate titlePanelDidCreateTitleClip: clip];
    }
  [_panel close];
}

#pragma mark - Preview Generation

- (void)updatePreview
{
  NSImage *preview = [self renderTitlePreview];
  [_previewView setFrameImage: preview];
}

/* Rendered exactly as the engine renders the video frame and then scaled
 * by the preview view, so sizes and placement match the video. */
- (NSImage *)renderTitlePreview
{
  if (_frameSize.width <= 0 || _frameSize.height <= 0)
    [NSException raise: NSInternalInconsistencyException
                format: @"TitlePanel needs the project's frame size"];
  return [VETitleRenderer imageForTitlePayload: [self currentPayload]
                                     frameSize: _frameSize];
}

#pragma mark - Clip Creation

/* What the editor currently shows, in the form stored on the clip; the
 * preview draws from the same dictionary. */
- (NSDictionary *)currentPayload
{
  NSString *text = _textField.stringValue;
  if (text.length == 0)
    text = @"Title";

  NSMutableDictionary *payload = [NSMutableDictionary dictionary];
  payload[VETitleTextKey] = text;
  payload[VETitleFontNameKey] = _selectedFont.fontName ?: @"Helvetica";
  payload[VETitleFontSizeKey] = @(_selectedFont.pointSize ?: 48);
  payload[VETitleColorHexKey] = [self hexStringFromColor: _selectedTextColor];
  /* A title without a background color has no background at all. */
  if (_backgroundToggle.state == NSOnState)
    {
      payload[VETitleBackgroundColorHexKey] =
        [self hexStringFromColor: _selectedBgColor];
      payload[VETitleBackgroundAlphaKey] = @(_selectedBgAlpha);
    }
  payload[VETitleAlignmentKey] = _selectedAlignment ?: @"center";
  payload[VETitlePositionXKey] = @([_positionXSlider doubleValue]);
  payload[VETitlePositionYKey] = @([_positionYSlider doubleValue]);
  payload[VETitleFadeInSecondsKey] = @(_fadeInSlider.doubleValue);
  payload[VETitleFadeOutSecondsKey] = @(_fadeOutSlider.doubleValue);
  payload[VETitleAnimationDurationKey] = @(_selectedAnimationDuration);
  return payload;
}

/* A fresh title clip from what the panel shows. An existing clip is left
 * alone here: its new look travels to the delegate, which puts it on the
 * command stack. */
- (VEClip *)createOrUpdateClip
{
  NSDictionary *payload = [self currentPayload];


  VEClip *clip = [VEClip titleClipWithText: payload[VETitleTextKey]
                           durationSeconds: 5.0];
  clip.titlePayload = payload;
  clip.autoMotionPreset = _selectedMotionPreset;
  return clip;
}

#pragma mark - NSWindowDelegate

- (void)windowWillClose:(NSNotification *)notification
{
  (void)notification;
  [[NSFontManager sharedFontManager] setAction: @selector(changeFont:)];
  [_panel release];
  _panel = nil;
}

#pragma mark - Color Utilities

- (NSColor *)colorFromHexString:(NSString *)hex
{
  if (hex == nil || hex.length < 7)
    return [NSColor blackColor];

  NSString *clean = [hex stringByReplacingOccurrencesOfString: @"#" withString: @""];
  if (clean.length != 6)
    return [NSColor blackColor];

  unsigned int rgb = 0;
  NSScanner *scanner = [NSScanner scannerWithString: clean];
  [scanner scanHexInt: &rgb];

  CGFloat r = ((rgb >> 16) & 0xFF) / 255.0;
  CGFloat g = ((rgb >> 8) & 0xFF) / 255.0;
  CGFloat b = (rgb & 0xFF) / 255.0;
  return [NSColor colorWithRed: r green: g blue: b alpha: 1.0];
}

- (NSString *)hexStringFromColor:(NSColor *)color
{
  CGFloat r, g, b, a;
  NSColor *rgb = [color colorUsingColorSpaceName: NSDeviceRGBColorSpace];
  [rgb getRed: &r green: &g blue: &b alpha: &a];

  return [NSString stringWithFormat: @"#%02X%02X%02X",
          (int)(r * 255), (int)(g * 255), (int)(b * 255)];
}

@end
