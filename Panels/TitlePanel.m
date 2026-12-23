/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TitlePanel.h"
#import "VEMenuChoices.h"

#import "VEClip.h"
#import "VENumberText.h"
#import "VEViewerFrameView.h"
#import "VEAutoMotionPreset.h"
#import "VETitleTemplate.h"
#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"
#import "VETitleRenderer.h"
#import "VEHexColor.h"

/* The words of the title. Keys are offered to the buttons of a window before
 * the text gets them, so without this Return would press Done. */
@interface VETitleTextView : NSTextView
@end

@implementation VETitleTextView

- (BOOL)performKeyEquivalent:(NSEvent *)event
{
  NSUInteger modifiers = [event modifierFlags]
    & (NSCommandKeyMask | NSControlKeyMask | NSAlternateKeyMask);
  if (modifiers == 0 && [[self window] firstResponder] == self
      && [[event characters] isEqualToString: @"\r"])
    {
      [self keyDown: event];
      return YES;
    }
  return [super performKeyEquivalent: event];
}

@end

@interface TitlePanel () <NSWindowDelegate, NSTextViewDelegate>

@property (nonatomic, retain) NSWindow *panel;
@property (nonatomic, retain) NSTextView *textView;
@property (nonatomic, retain) NSButton *fontButton;
@property (nonatomic, retain) NSColorWell *textColorWell;
@property (nonatomic, retain) NSColorWell *bgColorWell;
@property (nonatomic, retain) NSPopUpButton *backgroundPopup;
@property (nonatomic, retain) NSSlider *positionXSlider;
@property (nonatomic, retain) NSSlider *positionYSlider;
@property (nonatomic, retain) NSTextField *positionXLabel;
@property (nonatomic, retain) NSTextField *positionYLabel;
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
/* The film under the title; nil when there is none. */
@property (nonatomic, retain) NSImage *filmPicture;
/* What the title was made for, see VETitleRoleKey. */
@property (nonatomic, copy) NSString *role;

@end

/* How long a title is, and how long a line of credits is in the picture. */
static const double kTitleSeconds = 5.0;
static const double kSecondsAcrossFrame = 7.0;
static const CGFloat kTextAreaHeight = 58;
/* The style a new title starts from. */
typedef NS_ENUM(NSInteger, TitleBackground) {
  TitleBackgroundNone = 0,
  TitleBackgroundPlate = 1,
  TitleBackgroundFrame = 2
};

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
  [_editingClip release];
  [_role release];
  [_panel release];
  [_textView release];
  [_fontButton release];
  [_textColorWell release];
  [_bgColorWell release];
  [_backgroundPopup release];
  [_filmPicture release];
  [_positionXSlider release];
  [_positionYSlider release];
  [_positionXLabel release];
  [_positionYLabel release];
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
  /* Owned: the clip may be deleted while its title is being edited. */
  self.editingClip = clip;

  if (_panel == nil)
    [self buildPanel];

  self.filmPicture = [_delegate titlePanel: self filmWithoutTitleClip: clip];
  [self loadClipIntoUI: clip];

  [_panel center];
  [_panel makeKeyAndOrderFront: nil];
  /* The words come first: typing replaces what stands there. */
  [_panel makeFirstResponder: _textView];
  [_textView selectAll: nil];
}

#pragma mark - UI Loading

- (void)loadClipIntoUI:(VEClip *)clip
{
  if (clip != nil && clip.titlePayload != nil)
    {
      NSDictionary *payload = clip.titlePayload;

      [_textView setString: payload[VETitleTextKey] ?: @""];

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

      self.role = payload[VETitleRoleKey];
      [self showBackground: payload[VETitleBackgroundColorHexKey] != nil
                     plate: [payload[VETitlePlateKey] boolValue]];

      NSNumber *placeX = payload[VETitlePositionXKey];
      NSNumber *placeY = payload[VETitlePositionYKey];
      [_positionXSlider setDoubleValue:
        placeX != nil ? [placeX doubleValue] : 0.5];
      [_positionYSlider setDoubleValue:
        placeY != nil ? [placeY doubleValue] : 0.5];
      [self updatePositionLabel];

      [_fadeInSlider setDoubleValue: [payload[VETitleFadeInSecondsKey] doubleValue]];
      [_fadeOutSlider setDoubleValue: [payload[VETitleFadeOutSecondsKey] doubleValue]];
      [self updateFadeLabels];

      _selectedMotionPreset = clip.autoMotionPreset;
    }
  else
    {
      [_textView setString: _(@"Title Text")];
      VETitleTemplate *style = [VETitleTemplate templateWithID: kDefaultStyleID];
      if (style == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"Title style %@ is missing", kDefaultStyleID];
      [_stylePopup selectItemWithTitle: _(style.name)];
      self.role = nil;
      [self applyStyle: style];
      _selectedMotionPreset = VEAutoMotionPresetNone;
    }

  [_motionPopup selectItemWithTag: _selectedMotionPreset];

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
    _(@"Style:"), _(@"Text:"), _(@"Font:"), _(@"Text Color:"), _(@"Background:"),
    _(@"Position X:"), _(@"Position Y:"), _(@"Fade In:"), _(@"Fade Out:"), _(@"Motion:")]];
  CGFloat formWidth = labelWidth + METRICS_SPACE_8 + fieldWidth;
  CGFloat contentWidth = METRICS_CONTENT_SIDE_MARGIN + formWidth + METRICS_SPACE_20
                         + previewWidth + METRICS_CONTENT_SIDE_MARGIN;

  _panel = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, contentWidth, previewHeight)
                                       styleMask: (NSTitledWindowMask
                                                  | NSClosableWindowMask
                                                  | NSMiniaturizableWindowMask)
                                         backing: NSBackingStoreBuffered
                                           defer: NO];
  [_panel setTitle: _(@"Title Editor")];
  [_panel setDelegate: self];
  [_panel setReleasedWhenClosed: NO];

  NSView *content = _panel.contentView;
  VEDialogLayout *layout = [[VEDialogLayout alloc] initWithView: content
                                                            left: METRICS_CONTENT_SIDE_MARGIN
                                                      labelWidth: labelWidth];

  NSMutableArray *templateNames = [NSMutableArray array];
  for (VETitleTemplate *tmpl in _templates)
    [templateNames addObject: _(tmpl.name)];

  _stylePopup = [[VEDialogLayout popUpButtonWithItems: templateNames
                                                width: fieldWidth] retain];
  [_stylePopup setTarget: self];
  [_stylePopup setAction: @selector(styleChanged:)];
  [layout addRowWithLabel: _(@"Style:") controls: @[_stylePopup]];

  [layout addRowWithLabel: _(@"Text:")
                 controls: @[[self textAreaWithWidth: fieldWidth]]];

  _fontButton = [[VEDialogLayout pushButtonWithTitle: _(@"Helvetica 48")
                                              target: self
                                              action: @selector(showFontPanel:)] retain];
  /* The title names the chosen font and changes; a fixed width keeps the
   * row stable. */
  [_fontButton setFrameSize: NSMakeSize(fieldWidth, NSHeight([_fontButton frame]))];
  [layout addRowWithLabel: _(@"Font:") controls: @[_fontButton]];

  [layout beginGroup];
  _textColorWell = [[NSColorWell alloc] initWithFrame:
    NSMakeRect(0, 0, colorWellWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [_textColorWell setColor: [NSColor whiteColor]];
  [_textColorWell setTarget: self];
  [_textColorWell setAction: @selector(textColorDidChange:)];
  [layout addRowWithLabel: _(@"Text Color:") controls: @[_textColorWell]];

  _bgColorWell = [[NSColorWell alloc] initWithFrame:
    NSMakeRect(0, 0, colorWellWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [_bgColorWell setColor: [NSColor blackColor]];
  [_bgColorWell setTarget: self];
  [_bgColorWell setAction: @selector(bgColorDidChange:)];
  _backgroundPopup = [[VEDialogLayout popUpButtonWithItems: @[]
    width: fieldWidth - colorWellWidth - METRICS_SPACE_12] retain];
  for (NSArray *choice in @[
         @[ _(@"No Background"), @(TitleBackgroundNone) ],
         @[ _(@"Behind the Text"), @(TitleBackgroundPlate) ],
         @[ _(@"Full Frame"), @(TitleBackgroundFrame) ] ])
    {
      [_backgroundPopup addItemWithTitle: choice[0]];
      [[_backgroundPopup lastItem] setTag: [choice[1] integerValue]];
    }
  [_backgroundPopup setTarget: self];
  [_backgroundPopup setAction: @selector(backgroundChanged:)];
  [layout addRowWithLabel: _(@"Background:")
                 controls: @[_bgColorWell, _backgroundPopup]];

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
  _positionXLabel = [[VEDialogLayout valueLabelWithString: @"50%"
                                                    width: valueWidth] retain];
  _positionYLabel = [[VEDialogLayout valueLabelWithString: @"50%"
                                                    width: valueWidth] retain];
  [layout addRowWithLabel: _(@"Position X:")
                 controls: @[_positionXSlider, _positionXLabel]];
  [layout addRowWithLabel: _(@"Position Y:")
                 controls: @[_positionYSlider, _positionYLabel]];

  [layout beginGroup];
  _fadeInSlider = [[VEDialogLayout sliderWithWidth: sliderWidth
                                          minValue: 0.0
                                          maxValue: 3.0] retain];
  [_fadeInSlider setDoubleValue: 0.5];
  [_fadeInSlider setTarget: self];
  [_fadeInSlider setAction: @selector(fadeInChanged:)];
  _fadeInLabel = [[VEDialogLayout valueLabelWithString:
    [VENumberText stringWithFormat: @"%.1f s", 0.5]
                                                 width: valueWidth] retain];
  [layout addRowWithLabel: _(@"Fade In:") controls: @[_fadeInSlider, _fadeInLabel]];

  _fadeOutSlider = [[VEDialogLayout sliderWithWidth: sliderWidth
                                           minValue: 0.0
                                           maxValue: 3.0] retain];
  [_fadeOutSlider setDoubleValue: 0.5];
  [_fadeOutSlider setTarget: self];
  [_fadeOutSlider setAction: @selector(fadeOutChanged:)];
  _fadeOutLabel = [[VEDialogLayout valueLabelWithString:
    [VENumberText stringWithFormat: @"%.1f s", 0.5]
                                                  width: valueWidth] retain];
  [layout addRowWithLabel: _(@"Fade Out:") controls: @[_fadeOutSlider, _fadeOutLabel]];

  _motionPopup = [[VEDialogLayout popUpButtonWithItems: @[] width: fieldWidth]
                   retain];
  [VEMenuChoices addMotionPresetsToMenu: [_motionPopup menu]];
  [_motionPopup setTarget: self];
  [_motionPopup setAction: @selector(motionChanged:)];
  [layout addRowWithLabel: _(@"Motion:") controls: @[_motionPopup]];

  _previewContainer = [[NSView alloc] initWithFrame:
    NSMakeRect(0, 0, previewWidth, previewHeight)];
  [content addSubview: _previewContainer];

  _previewView = [[VEViewerFrameView alloc] initWithFrame: [_previewContainer bounds]];
  [_previewView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [_previewContainer addSubview: _previewView];

  _cancelButton = [[VEDialogLayout pushButtonWithTitle: _(@"Cancel")
                                                target: self
                                                action: @selector(cancelAction:)] retain];
  [_cancelButton setKeyEquivalent: @"\e"];
  _doneButton = [[VEDialogLayout pushButtonWithTitle: _(@"Done")
                                              target: self
                                              action: @selector(doneAction:)] retain];
  [_doneButton setKeyEquivalent: @"\r"];

  [_stylePopup setToolTip:
    _(@"A ready-made look to start from; everything below can be changed")];
  [[_textView enclosingScrollView] setToolTip:
    _(@"The words of the title. Return begins a new line; several lines in the "
      @"style Credit Roll move up through the picture.")];
  [_fontButton setToolTip: _(@"Choose another font or size")];
  [_textColorWell setToolTip: _(@"The color of the letters")];
  [_bgColorWell setToolTip: _(@"The color behind the letters")];
  [_backgroundPopup setToolTip:
    _(@"Behind the Text is a plate that keeps the words readable on any "
      @"picture, as a Lower Third has it. Full Frame covers the whole film")];
  [_positionXSlider setToolTip: _(@"Move the title to the left or right")];
  [_positionYSlider setToolTip: _(@"Move the title up or down")];
  [_fadeInSlider setToolTip: _(@"How long the title takes to appear")];
  [_fadeOutSlider setToolTip: _(@"How long the title takes to disappear")];
  [_motionPopup setToolTip: _(@"Roll carries several lines up through the frame, as credits do. A zoom or pan chosen here is added to that movement")];
  [_previewView setToolTip: _(@"The title as it will look in the film")];
  [_cancelButton setToolTip: _(@"Close without changing anything")];
  [_doneButton setToolTip: _(@"Put the title into the film")];

  layout.minimumHeight = previewHeight;
  CGFloat contentHeight = [layout finishInWindow: _panel
                                         buttons: @[_doneButton, _cancelButton]];
  [layout release];

  [_previewContainer setFrameOrigin:
    NSMakePoint(contentWidth - METRICS_CONTENT_SIDE_MARGIN - previewWidth,
                contentHeight - METRICS_CONTENT_TOP_MARGIN - previewHeight)];
}

/* Several lines, so that credits can be written; three are visible. */
- (NSScrollView *)textAreaWithWidth:(CGFloat)width
{
  NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:
    NSMakeRect(0, 0, width, kTextAreaHeight)] autorelease];
  [scroll setBorderType: NSBezelBorder];
  [scroll setHasVerticalScroller: YES];
  [scroll setAutohidesScrollers: YES];
  NSSize size = [scroll contentSize];
  _textView = [[VETitleTextView alloc] initWithFrame:
    NSMakeRect(0, 0, size.width, size.height)];
  [_textView setMinSize: size];
  [_textView setMaxSize: NSMakeSize(size.width, 1e7)];
  [_textView setVerticallyResizable: YES];
  [_textView setHorizontallyResizable: NO];
  [[_textView textContainer] setContainerSize: NSMakeSize(size.width, 1e7)];
  [[_textView textContainer] setWidthTracksTextView: YES];
  [_textView setRichText: NO];
  [_textView setUsesFontPanel: NO];
  [_textView setAllowsUndo: YES];
  [_textView setFont: METRICS_FONT_SYSTEM_REGULAR_13];
  [_textView setDelegate: self];
  [scroll setDocumentView: _textView];
  return scroll;
}

/* Return belongs to the text; Tab goes on to the next control as in any
 * other field. */
- (BOOL)textView:(NSTextView *)view doCommandBySelector:(SEL)command
{
  if (sel_isEqual(command, @selector(insertTab:)))
    [_panel selectKeyViewFollowingView: view];
  else if (sel_isEqual(command, @selector(insertBacktab:)))
    [_panel selectKeyViewPrecedingView: view];
  else
    return NO;
  return YES;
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

  [self showBackground: tmpl.hasBackground plate: tmpl.hasPlate];

  [_positionXSlider setDoubleValue: tmpl.positionX];
  [_positionYSlider setDoubleValue: tmpl.positionY];
  [self updatePositionLabel];

  [_fadeInSlider setDoubleValue: tmpl.fadeIn];
  [_fadeOutSlider setDoubleValue: tmpl.fadeOut];
  [self updateFadeLabels];
}

- (void)showBackground:(BOOL)background plate:(BOOL)plate
{
  [_backgroundPopup selectItemWithTag: !background ? TitleBackgroundNone
    : plate ? TitleBackgroundPlate : TitleBackgroundFrame];
}

- (void)updateOwnMotion
{
  NSInteger none = [_motionPopup indexOfItemWithTag: VEAutoMotionPresetNone];
  [[_motionPopup itemAtIndex: none] setTitle:
    [VEMenuChoices ownMotionOfTitlePayload: [self currentPayload]]];
  [_motionPopup synchronizeTitleAndSelectedItem];
}

- (void)updateFadeLabels
{
  [_fadeInLabel setStringValue:
    [VENumberText stringWithFormat: @"%.1f s", [_fadeInSlider doubleValue]]];
  [_fadeOutLabel setStringValue:
    [VENumberText stringWithFormat: @"%.1f s", [_fadeOutSlider doubleValue]]];
}

- (void)textDidChange:(NSNotification *)notification
{
  (void)notification;
  [self updatePreview];
}

- (void)textColorDidChange:(id)sender
{
  self.selectedTextColor = [sender color];
  [self updatePreview];
}

- (void)bgColorDidChange:(id)sender
{
  self.selectedBgColor = [sender color];
  [self updatePreview];
}

- (void)backgroundChanged:(id)sender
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
  [_positionXLabel setStringValue:
    [NSString stringWithFormat: @"%.0f%%", [_positionXSlider doubleValue] * 100.0]];
  [_positionYLabel setStringValue:
    [NSString stringWithFormat: @"%.0f%%", [_positionYSlider doubleValue] * 100.0]];
}

- (void)fadeInChanged:(id)sender
{
  (void)sender;
  [self updateFadeLabels];
  [self updatePreview];
}

- (void)fadeOutChanged:(id)sender
{
  (void)sender;
  [self updateFadeLabels];
  [self updatePreview];
}

- (void)motionChanged:(id)sender
{
  _selectedMotionPreset = (VEAutoMotionPreset)[[sender selectedItem] tag];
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
  /* A title without words would be a clip nobody can see. */
  NSString *words = [[_textView string] stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  [_doneButton setEnabled: [words length] > 0];
  [self updateOwnMotion];
  [_previewView setFrameImage: [self titleOverFilm]];
}

- (NSImage *)titleOverFilm
{
  NSImage *title = [self renderTitlePreview];
  if (_filmPicture == nil)
    return title;
  NSRect frame = NSMakeRect(0, 0, _frameSize.width, _frameSize.height);
  NSImage *both = [[[NSImage alloc] initWithSize: _frameSize] autorelease];
  [both lockFocus];
  [_filmPicture drawInRect: frame fromRect: NSZeroRect
                 operation: NSCompositeCopy fraction: 1.0];
  [title drawInRect: frame fromRect: NSZeroRect
          operation: NSCompositeSourceOver fraction: 1.0];
  [both unlockFocus];
  return both;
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
  NSString *text = [[[_textView string] copy] autorelease];
  NSMutableDictionary *payload = [NSMutableDictionary dictionary];
  payload[VETitleTextKey] = text;
  payload[VETitleFontNameKey] = _selectedFont.fontName ?: @"Helvetica";
  payload[VETitleFontSizeKey] = @(_selectedFont.pointSize ?: 48);
  payload[VETitleColorHexKey] = [self hexStringFromColor: _selectedTextColor];
  /* A title without a background color has no background at all. */
  NSInteger background = [[_backgroundPopup selectedItem] tag];
  if (background != TitleBackgroundNone)
    {
      payload[VETitleBackgroundColorHexKey] =
        [self hexStringFromColor: _selectedBgColor];
      payload[VETitleBackgroundAlphaKey] = @(_selectedBgAlpha);
    }
  if (background == TitleBackgroundPlate)
    payload[VETitlePlateKey] = @YES;
  if (_role != nil)
    payload[VETitleRoleKey] = _role;
  payload[VETitleAlignmentKey] = _selectedAlignment ?: @"center";
  payload[VETitlePositionXKey] = @([_positionXSlider doubleValue]);
  payload[VETitlePositionYKey] = @([_positionYSlider doubleValue]);
  payload[VETitleFadeInSecondsKey] = @(_fadeInSlider.doubleValue);
  payload[VETitleFadeOutSecondsKey] = @(_fadeOutSlider.doubleValue);
  payload[VETitleAnimationDurationKey] = @(_selectedAnimationDuration);
  return payload;
}

/* Several lines that move are credits: they come in below the frame and are
 * gone above it, at a pace at which each of them can be read. */
- (double)secondsForPayload:(NSDictionary *)payload
{
  if ([payload[VETitleAnimationDurationKey] doubleValue] <= 0.0
      || [payload[VETitleTextKey] rangeOfString: @"\n"].location == NSNotFound)
    return kTitleSeconds;
  double height = [VETitleRenderer heightOfTextInTitlePayload: payload
                                                    frameSize: _frameSize
                                                   pixelScale: 1.0];
  return MAX(kTitleSeconds,
             round(kSecondsAcrossFrame * (1.0 + height / _frameSize.height)));
}

/* A fresh title clip from what the panel shows. An existing clip is left
 * alone here: its new look travels to the delegate, which puts it on the
 * command stack. */
- (VEClip *)createOrUpdateClip
{
  NSDictionary *payload = [self currentPayload];

  VEClip *clip = [VEClip titleClipWithText: payload[VETitleTextKey]
                           durationSeconds: [self secondsForPayload: payload]];
  clip.titlePayload = payload;
  clip.autoMotionPreset = _selectedMotionPreset;
  return clip;
}

#pragma mark - NSWindowDelegate

- (void)windowWillClose:(NSNotification *)notification
{
  (void)notification;
  [[NSFontManager sharedFontManager] setAction: @selector(changeFont:)];
  if ([NSFontPanel sharedFontPanelExists])
    [[NSFontPanel sharedFontPanel] orderOut: nil];
}

#pragma mark - Color Utilities

- (NSColor *)colorFromHexString:(NSString *)hex
{
  return VEColorFromHexString(hex) ?: [NSColor blackColor];
}

- (NSString *)hexStringFromColor:(NSColor *)color
{
  return VEHexStringFromColor(color);
}

@end
