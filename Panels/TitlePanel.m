/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TitlePanel.h"

#import "VEClip.h"
#import "VEViewerFrameView.h"
#import "VEAutoMotionPreset.h"

@interface TitleTemplate : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *fontName;
@property (nonatomic, assign) CGFloat fontSize;
@property (nonatomic, copy) NSString *textColorHex;
@property (nonatomic, copy) NSString *bgColorHex;
@property (nonatomic, copy) NSString *alignment;
@property (nonatomic, assign) BOOL hasBackground;
@property (nonatomic, assign) double fadeIn;
@property (nonatomic, assign) double fadeOut;
@end

@implementation TitleTemplate
@end

@interface TitlePanel () <NSWindowDelegate>

@property (nonatomic, retain) NSWindow *panel;
@property (nonatomic, retain) NSTableView *templateTable;
@property (nonatomic, retain) NSTextField *textField;
@property (nonatomic, retain) NSButton *fontButton;
@property (nonatomic, retain) NSColorWell *textColorWell;
@property (nonatomic, retain) NSColorWell *bgColorWell;
@property (nonatomic, retain) NSButton *backgroundToggle;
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
@property (nonatomic, retain) NSArray<TitleTemplate *> *templates;
@property (nonatomic, retain) NSPopUpButton *motionPopup;
@property (nonatomic, assign) VEAutoMotionPreset selectedMotionPreset;

@end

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
      [self buildTemplates];
      _selectedFont = [[NSFont systemFontOfSize: 48] retain];
      _selectedTextColor = [[NSColor whiteColor] retain];
      _selectedBgColor = [[NSColor blackColor] retain];
    }
  return self;
}

- (void)dealloc
{
  [_panel release];
  [_templateTable release];
  [_textField release];
  [_fontButton release];
  [_textColorWell release];
  [_bgColorWell release];
  [_backgroundToggle release];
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
  [super dealloc];
}

- (void)buildTemplates
{
  TitleTemplate *centered = [[TitleTemplate alloc] init];
  centered.name = @"Centered";
  centered.fontName = @"Helvetica";
  centered.fontSize = 48;
  centered.textColorHex = @"#FFFFFF";
  centered.bgColorHex = @"#000000";
  centered.alignment = @"center";
  centered.hasBackground = YES;
  centered.fadeIn = 0.5;
  centered.fadeOut = 0.5;

  TitleTemplate *lowerThird = [[TitleTemplate alloc] init];
  lowerThird.name = @"Lower Third";
  lowerThird.fontName = @"Helvetica";
  lowerThird.fontSize = 32;
  lowerThird.textColorHex = @"#FFFFFF";
  lowerThird.bgColorHex = @"#333333";
  lowerThird.alignment = @"left";
  lowerThird.hasBackground = YES;
  lowerThird.fadeIn = 0.3;
  lowerThird.fadeOut = 0.3;

  TitleTemplate *minimal = [[TitleTemplate alloc] init];
  minimal.name = @"Minimal";
  minimal.fontName = @"Helvetica";
  minimal.fontSize = 36;
  minimal.textColorHex = @"#FFFFFF";
  minimal.bgColorHex = @"#000000";
  minimal.alignment = @"center";
  minimal.hasBackground = NO;
  minimal.fadeIn = 0.0;
  minimal.fadeOut = 0.5;

  TitleTemplate *bold = [[TitleTemplate alloc] init];
  bold.name = @"Bold";
  bold.fontName = @"Helvetica-Bold";
  bold.fontSize = 64;
  bold.textColorHex = @"#FFFF00";
  bold.bgColorHex = @"#000000";
  bold.alignment = @"center";
  bold.hasBackground = YES;
  bold.fadeIn = 0.5;
  bold.fadeOut = 0.5;

  TitleTemplate *subtle = [[TitleTemplate alloc] init];
  subtle.name = @"Subtle";
  subtle.fontName = @"Helvetica";
  subtle.fontSize = 24;
  subtle.textColorHex = @"#CCCCCC";
  subtle.bgColorHex = @"#111111";
  subtle.alignment = @"center";
  subtle.hasBackground = YES;
  subtle.fadeIn = 1.0;
  subtle.fadeOut = 1.0;

  _templates = @[centered, lowerThird, minimal, bold, subtle];
  [centered release];
  [lowerThird release];
  [minimal release];
  [bold release];
  [subtle release];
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

      [_backgroundToggle setState: clip.titlePayload[VETitleBackgroundColorHexKey] != nil ? NSOnState : NSOffState];

      [_fadeInSlider setDoubleValue: [payload[VETitleFadeInSecondsKey] doubleValue]];
      [_fadeOutSlider setDoubleValue: [payload[VETitleFadeOutSecondsKey] doubleValue]];

      _selectedMotionPreset = clip.autoMotionPreset;
    }
  else
    {
      [_textField setStringValue: @"Title Text"];
      [_selectedFont release];
      _selectedFont = [[NSFont systemFontOfSize: 48] retain];
      [self updateFontButtonTitle];
      [_textColorWell setColor: [NSColor whiteColor]];
      [_bgColorWell setColor: [NSColor blackColor]];
      [_backgroundToggle setState: NSOnState];
      [_fadeInSlider setDoubleValue: 0.5];
      [_fadeOutSlider setDoubleValue: 0.5];
      _selectedMotionPreset = VEAutoMotionPresetNone;
    }

  /* Update motion popup selection */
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
  NSRect frame = NSMakeRect(0, 0, 640, 480);
  _panel = [[NSWindow alloc] initWithContentRect: frame
                                       styleMask: (NSTitledWindowMask
                                                  | NSClosableWindowMask
                                                  | NSMiniaturizableWindowMask)
                                         backing: NSBackingStoreBuffered
                                           defer: NO];
  [_panel setTitle: @"Title Editor"];
  [_panel setDelegate: self];

  NSView *content = _panel.contentView;
  CGFloat y = 460;

  /* Template gallery on the left */
  NSTextField *label = [[NSTextField alloc] initWithFrame: NSMakeRect(10, y, 150, 18)];
  [label setStringValue: @"Templates"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  y -= 130;

  _templateTable = [[NSTableView alloc] initWithFrame: NSMakeRect(10, y, 150, 120)];
  NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier: @"name"];
  [col setTitle: @"Template"];
  [_templateTable addTableColumn: col];
  [col release];
  [_templateTable setDataSource: self];
  [_templateTable setDelegate: self];
  [_templateTable selectRowIndexes: [NSIndexSet indexSetWithIndex: 0]
              byExtendingSelection: NO];
  [content addSubview: _templateTable];

  /* Right side: editing controls */
  CGFloat rightX = 180;
  CGFloat rightW = 440;
  CGFloat fieldH = 22;

  y = 460;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(rightX, y, 80, fieldH)];
  [label setStringValue: @"Text:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _textField = [[NSTextField alloc] initWithFrame: NSMakeRect(rightX + 85, y, rightW - 85, fieldH)];
  [_textField setPlaceholderString: @"Enter title text"];
  [_textField setTarget: self];
  [_textField setAction: @selector(textDidChange:)];
  [content addSubview: _textField];

  y -= fieldH + 8;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(rightX, y, 80, fieldH)];
  [label setStringValue: @"Font:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _fontButton = [[NSButton alloc] initWithFrame: NSMakeRect(rightX + 85, y, 200, fieldH)];
  [_fontButton setTitle: @"Helvetica 48"];
  [_fontButton setTarget: self];
  [_fontButton setAction: @selector(showFontPanel:)];
  [content addSubview: _fontButton];

  y -= fieldH + 8;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(rightX, y, 80, fieldH)];
  [label setStringValue: @"Text Color:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _textColorWell = [[NSColorWell alloc] initWithFrame: NSMakeRect(rightX + 85, y, 50, fieldH)];
  [_textColorWell setColor: [NSColor whiteColor]];
  [_textColorWell setTarget: self];
  [_textColorWell setAction: @selector(textColorDidChange:)];
  [content addSubview: _textColorWell];

  y -= fieldH + 8;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(rightX, y, 100, fieldH)];
  [label setStringValue: @"Background:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _bgColorWell = [[NSColorWell alloc] initWithFrame: NSMakeRect(rightX + 85, y, 50, fieldH)];
  [_bgColorWell setColor: [NSColor blackColor]];
  [_bgColorWell setTarget: self];
  [_bgColorWell setAction: @selector(bgColorDidChange:)];
  [content addSubview: _bgColorWell];

  _backgroundToggle = [[NSButton alloc] initWithFrame: NSMakeRect(rightX + 145, y, 120, fieldH)];
  [_backgroundToggle setTitle: @"Show Background"];
  [_backgroundToggle setButtonType: NSSwitchButton];
  [_backgroundToggle setState: NSOnState];
  [_backgroundToggle setTarget: self];
  [_backgroundToggle setAction: @selector(backgroundToggleChanged:)];
  [content addSubview: _backgroundToggle];

  y -= fieldH + 8;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(rightX, y, 80, fieldH)];
  [label setStringValue: @"Fade In:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _fadeInSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(rightX + 85, y, 200, fieldH)];
  [_fadeInSlider setMinValue: 0.0];
  [_fadeInSlider setMaxValue: 3.0];
  [_fadeInSlider setDoubleValue: 0.5];
  [_fadeInSlider setTarget: self];
  [_fadeInSlider setAction: @selector(fadeInChanged:)];
  [content addSubview: _fadeInSlider];

  _fadeInLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(rightX + 295, y, 50, fieldH)];
  [_fadeInLabel setStringValue: @"0.5s"];
  [_fadeInLabel setEditable: NO];
  [_fadeInLabel setBordered: NO];
  [content addSubview: _fadeInLabel];

  y -= fieldH + 8;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(rightX, y, 80, fieldH)];
  [label setStringValue: @"Fade Out:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _fadeOutSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(rightX + 85, y, 200, fieldH)];
  [_fadeOutSlider setMinValue: 0.0];
  [_fadeOutSlider setMaxValue: 3.0];
  [_fadeOutSlider setDoubleValue: 0.5];
  [_fadeOutSlider setTarget: self];
  [_fadeOutSlider setAction: @selector(fadeOutChanged:)];
  [content addSubview: _fadeOutSlider];

  _fadeOutLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(rightX + 295, y, 50, fieldH)];
  [_fadeOutLabel setStringValue: @"0.5s"];
  [_fadeOutLabel setEditable: NO];
  [_fadeOutLabel setBordered: NO];
  [content addSubview: _fadeOutLabel];

  /* Image Motion popup for title clips (SPEC 22) */
  y -= fieldH + 12;
  label = [[NSTextField alloc] initWithFrame: NSMakeRect(rightX, y, 80, fieldH)];
  [label setStringValue: @"Motion:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _motionPopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(rightX + 85, y, 140, fieldH)
                                          pullsDown: NO];
  [_motionPopup addItemsWithTitles: @[
    VEAutoMotionPresetGetTitle(VEAutoMotionPresetNone),
    VEAutoMotionPresetGetTitle(VEAutoMotionPresetSlowZoomIn),
    VEAutoMotionPresetGetTitle(VEAutoMotionPresetSlowZoomOut),
    VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanLeft),
    VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanRight),
    VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanAndZoom)
  ]];
  [_motionPopup setTarget: self];
  [_motionPopup setAction: @selector(motionChanged:)];
  [content addSubview: _motionPopup];
  [_motionPopup release];

  /* Preview container */
  y -= 170;
  _previewContainer = [[NSView alloc] initWithFrame: NSMakeRect(rightX, y, rightW, 140)];
  [content addSubview: _previewContainer];

  _previewView = [[VEViewerFrameView alloc] initWithFrame: [_previewContainer bounds]];
  [_previewView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [_previewContainer addSubview: _previewView];

  /* Bottom buttons */
  _cancelButton = [[NSButton alloc] initWithFrame: NSMakeRect(rightX + rightW - 170, 10, 80, 28)];
  [_cancelButton setTitle: @"Cancel"];
  [_cancelButton setTarget: self];
  [_cancelButton setAction: @selector(cancelAction:)];
  [content addSubview: _cancelButton];

  _doneButton = [[NSButton alloc] initWithFrame: NSMakeRect(rightX + rightW - 85, 10, 80, 28)];
  [_doneButton setTitle: @"Done"];
  [_doneButton setTarget: self];
  [_doneButton setAction: @selector(doneAction:)];
  [content addSubview: _doneButton];
}

#pragma mark - Actions

- (void)showFontPanel:(id)sender
{
  (void)sender;
  NSFontPanel *fontPanel = [NSFontPanel sharedFontPanel];
  [fontPanel setPanelFont: _selectedFont isMultiple: NO];
  [fontPanel orderFront: nil];
}

- (void)fontDidChange:(id)sender
{
  NSFontManager *fm = [NSFontManager sharedFontManager];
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

- (void)textDidChange:(id)sender
{
  (void)sender;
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
  VEClip *clip = [self createOrUpdateClip];
  if (clip != nil)
    {
      if (_editingClip != nil)
        {
          if ([_delegate respondsToSelector: @selector(titlePanelDidUpdateTitleClip:)])
            [_delegate titlePanelDidUpdateTitleClip: clip];
        }
      else
        {
          if ([_delegate respondsToSelector: @selector(titlePanelDidCreateTitleClip:)])
            [_delegate titlePanelDidCreateTitleClip: clip];
        }
    }
  [_panel close];
}

#pragma mark - Preview Generation

- (void)updatePreview
{
  NSImage *preview = [self renderTitlePreview];
  [_previewView setFrameImage: preview];
}

- (NSImage *)renderTitlePreview
{
  NSSize size = NSMakeSize(640, 140);
  NSImage *image = [[NSImage alloc] initWithSize: size];

  [image lockFocus];

  if (_backgroundToggle.state == NSOnState)
    {
      [_selectedBgColor setFill];
      NSRectFill(NSMakeRect(0, 0, size.width, size.height));
    }

  NSString *text = _textField.stringValue;
  if (text.length == 0)
    text = @"Preview";

  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
  if ([_selectedFont.fontName containsString: @"Bold"])
    [style setAlignment: NSCenterTextAlignment];
  else
    [style setAlignment: NSCenterTextAlignment];

  NSDictionary *attrs = @{
    NSFontAttributeName: _selectedFont,
    NSForegroundColorAttributeName: _selectedTextColor,
    NSParagraphStyleAttributeName: style
  };

  NSSize textSize = [text sizeWithAttributes: attrs];
  NSPoint drawPoint = NSMakePoint((size.width - textSize.width) / 2.0,
                                  (size.height - textSize.height) / 2.0);
  [text drawAtPoint: drawPoint withAttributes: attrs];

  [style release];
  [image unlockFocus];

  return [image autorelease];
}

#pragma mark - Clip Creation

- (VEClip *)createOrUpdateClip
{
  NSString *text = _textField.stringValue;
  if (text.length == 0)
    text = @"Title";

  NSString *textHex = [self hexStringFromColor: _selectedTextColor];
  NSString *bgHex = [self hexStringFromColor: _selectedBgColor];
  NSString *fontName = _selectedFont.fontName ?: @"Helvetica";
  CGFloat fontSize = _selectedFont.pointSize ?: 48;

  NSDictionary *payload = @{
    VETitleTextKey: text,
    VETitleFontNameKey: fontName,
    VETitleFontSizeKey: @(fontSize),
    VETitleColorHexKey: textHex,
    VETitleBackgroundColorHexKey: bgHex,
    VETitleAlignmentKey: @"center",
    VETitleFadeInSecondsKey: @(_fadeInSlider.doubleValue),
    VETitleFadeOutSecondsKey: @(_fadeOutSlider.doubleValue)
  };

  if (_editingClip != nil)
    {
      _editingClip.titlePayload = payload;
      _editingClip.autoMotionPreset = _selectedMotionPreset;
      return _editingClip;
    }

  VEClip *clip = [VEClip titleClipWithText: text durationSeconds: 5.0];
  clip.titlePayload = payload;
  clip.autoMotionPreset = _selectedMotionPreset;
  return clip;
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

#pragma mark - NSTableViewDataSource

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
  (void)tableView;
  return [_templates count];
}

- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
  (void)tableView;
  (void)column;
  return _templates[row].name;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
  (void)notification;
  NSInteger row = [_templateTable selectedRow];
  if (row < 0 || row >= (NSInteger)[_templates count])
    return;

  TitleTemplate *tmpl = _templates[row];
  [_textField setStringValue: @"Title Text"];

  [_selectedFont release];
  _selectedFont = [[NSFont fontWithName: tmpl.fontName size: tmpl.fontSize] retain];
  if (_selectedFont == nil)
    _selectedFont = [[NSFont systemFontOfSize: tmpl.fontSize] retain];
  [self updateFontButtonTitle];

  [_selectedTextColor release];
  _selectedTextColor = [[self colorFromHexString: tmpl.textColorHex] retain];
  [_textColorWell setColor: _selectedTextColor];

  [_selectedBgColor release];
  _selectedBgColor = [[self colorFromHexString: tmpl.bgColorHex] retain];
  [_bgColorWell setColor: _selectedBgColor];

  [_backgroundToggle setState: tmpl.hasBackground ? NSOnState : NSOffState];

  [_fadeInSlider setDoubleValue: tmpl.fadeIn];
  [_fadeOutSlider setDoubleValue: tmpl.fadeOut];
  [_fadeInLabel setStringValue: [NSString stringWithFormat: @"%.1fs", tmpl.fadeIn]];
  [_fadeOutLabel setStringValue: [NSString stringWithFormat: @"%.1fs", tmpl.fadeOut]];

  [self updatePreview];
}

@end
