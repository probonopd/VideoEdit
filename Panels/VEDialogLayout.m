/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEDialogLayout.h"
#import "VELook.h"
#import "AppearanceMetrics.h"

/* Regular-size progress bars are drawn 20px high; the theme metrics do
 * not define them, so keep the value next to the other factories. */
static const CGFloat VEProgressBarHeight = 12.0;

static BOOL VEIsPlainLabel(NSView *view)
{
  if (![view isKindOfClass: [NSTextField class]])
    return NO;
  NSTextField *field = (NSTextField *)view;
  return ![field isEditable] && ![field isBezeled];
}

@implementation VEDialogLayout

@synthesize minimumHeight = _minimumHeight;
@synthesize labelsFillBackground = _labelsFillBackground;

#pragma mark - Control Factories

/* Returns an owned label so that callers can finish resizing it before it
 * is autoreleased, see -placeRowWithLabel:controls:x:isToggle:. */
+ (NSTextField *)newLabelWithString:(NSString *)string
{
  NSTextField *label = [[NSTextField alloc] initWithFrame: NSZeroRect];
  /* NSTextField defaults to an editable field; a label must look like part
   * of the window.  It is opaque in the window colour because transparent
   * labels showed stacked, bold-looking glyphs after repeated key window
   * changes. */
  [label setBezeled: NO];
  [label setBordered: NO];
  [label setEditable: NO];
  [label setSelectable: NO];
  [label setDrawsBackground: YES];
  [label setBackgroundColor: [NSColor windowBackgroundColor]];
  [label setFont: METRICS_FONT_SYSTEM_REGULAR_13];
  [label setStringValue: string];
  [label sizeToFit];
  return label;
}

+ (NSTextField *)labelWithString:(NSString *)string
{
  return [[self newLabelWithString: string] autorelease];
}

+ (NSTextField *)valueLabelWithString:(NSString *)string width:(CGFloat)width
{
  NSTextField *label = [self newLabelWithString: string];
  [label setFrameSize: NSMakeSize(width, NSHeight([label frame]))];
  return [label autorelease];
}

+ (NSTextField *)transparentLabelWithString:(NSString *)string
{
  NSTextField *label = [self newLabelWithString: string];
  [label setDrawsBackground: NO];
  return [label autorelease];
}

/* -boundingRectWithSize:options:attributes: returns the height of a single
 * line, so the text system measures. */
+ (CGFloat)heightOfText:(NSString *)text font:(NSFont *)font
                  width:(CGFloat)width
{
  NSTextStorage *storage = [[NSTextStorage alloc]
    initWithString: text attributes: @{ NSFontAttributeName: font }];
  NSLayoutManager *layout = [[NSLayoutManager alloc] init];
  /* A text field keeps two points free on either side. */
  NSTextContainer *container = [[NSTextContainer alloc]
    initWithContainerSize: NSMakeSize(MAX(1.0, width - 4.0), 1.0e6)];
  [container setLineFragmentPadding: 0.0];
  [layout addTextContainer: container];
  [storage addLayoutManager: layout];
  [layout glyphRangeForTextContainer: container];
  CGFloat height = ceil(NSHeight([layout usedRectForTextContainer: container]));
  [container release];
  [layout release];
  [storage release];
  return height;
}

+ (NSTextField *)noteWithString:(NSString *)string width:(CGFloat)width
{
  NSTextField *note = [self transparentLabelWithString: string];
  [note setFont: METRICS_FONT_SYSTEM_REGULAR_11];
  [[note cell] setWraps: YES];
  CGFloat height = [self heightOfText: string font: [note font] width: width];
  [note setFrameSize: NSMakeSize(width, height + 4.0)];
  return note;
}

+ (NSTextField *)groupTitleWithString:(NSString *)string
{
  NSTextField *label = [self newLabelWithString: string];
  [label setFont: METRICS_FONT_SYSTEM_BOLD_13];
  [label sizeToFit];
  return [label autorelease];
}

+ (NSTextField *)textFieldWithWidth:(CGFloat)width
{
  NSTextField *field = [[NSTextField alloc] initWithFrame:
    NSMakeRect(0, 0, width, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  /* The Eau theme makes new text fields unbezeled so that labels need no
   * setup; an editable field has to ask for its bezel. */
  [field setBezeled: YES];
  [field setFont: METRICS_FONT_SYSTEM_REGULAR_13];
  return [field autorelease];
}

+ (NSPopUpButton *)popUpButtonWithItems:(NSArray *)items width:(CGFloat)width
{
  NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame:
    NSMakeRect(0, 0, width, METRICS_TEXT_INPUT_FIELD_HEIGHT) pullsDown: NO];
  [popup addItemsWithTitles: items];
  return [popup autorelease];
}

+ (NSSlider *)sliderWithWidth:(CGFloat)width
                     minValue:(double)minValue
                     maxValue:(double)maxValue
{
  NSSlider *slider = [[NSSlider alloc] initWithFrame:
    NSMakeRect(0, 0, width, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [slider setMinValue: minValue];
  [slider setMaxValue: maxValue];
  return [slider autorelease];
}

+ (NSProgressIndicator *)progressBarWithWidth:(CGFloat)width
{
  NSProgressIndicator *bar = [[NSProgressIndicator alloc] initWithFrame:
    NSMakeRect(0, 0, width, VEProgressBarHeight)];
  return [bar autorelease];
}

+ (NSButton *)pushButtonWithTitle:(NSString *)title
                           target:(id)target
                           action:(SEL)action
{
  NSButton *button = [[NSButton alloc] initWithFrame: NSZeroRect];
  [button setButtonType: NSMomentaryPushInButton];
  [button setBezelStyle: [VELook pushButtonBezelStyle]];
  [button setTitle: title];
  [button setTarget: target];
  [button setAction: action];

  /* The pill shape needs about 24px on each side of the title; sizeToFit
   * would also change the fixed 20px height. */
  NSDictionary *attributes =
    [NSDictionary dictionaryWithObject: [button font]
                                forKey: NSFontAttributeName];
  CGFloat titleWidth = ceil([title sizeWithAttributes: attributes].width);
  CGFloat width = MAX(titleWidth + 2 * METRICS_SPACE_24,
                      METRICS_BUTTON_MIN_WIDTH);
  [button setFrameSize: NSMakeSize(width, METRICS_BUTTON_HEIGHT)];
  return [button autorelease];
}

+ (NSButton *)toggleButtonOfType:(NSButtonType)type
                           title:(NSString *)title
                          target:(id)target
                          action:(SEL)action
{
  NSButton *button = [[NSButton alloc] initWithFrame: NSZeroRect];
  [button setButtonType: type];
  [button setTitle: title];
  [button setTarget: target];
  [button setAction: action];
  [button sizeToFit];
  [button setFrameSize: NSMakeSize(ceil(NSWidth([button frame])),
                                   METRICS_RADIO_BUTTON_SIZE)];
  return [button autorelease];
}

+ (NSButton *)checkboxWithTitle:(NSString *)title
                         target:(id)target
                         action:(SEL)action
{
  return [self toggleButtonOfType: NSSwitchButton
                            title: title
                           target: target
                           action: action];
}

+ (NSButton *)radioButtonWithTitle:(NSString *)title
                            target:(id)target
                            action:(SEL)action
{
  return [self toggleButtonOfType: NSRadioButton
                            title: title
                           target: target
                           action: action];
}

+ (CGFloat)widthOfLabels:(NSArray *)strings
{
  CGFloat width = 0;
  for (NSString *string in strings)
    width = MAX(width, NSWidth([[self labelWithString: string] frame]));
  return ceil(width);
}

#pragma mark - Button Row

+ (void)placeButtons:(NSArray *)buttons inView:(NSView *)view
{
  CGFloat x = NSWidth([view bounds]) - METRICS_CONTENT_SIDE_MARGIN;
  for (NSButton *button in buttons)
    {
      /* Added before it is moved, see
       * -placeRowWithLabel:controls:x:isToggle:. */
      if ([button superview] != view)
        [view addSubview: button];
      x -= NSWidth([button frame]);
      [button setFrameOrigin:
        NSMakePoint(x, METRICS_CONTENT_BOTTOM_MARGIN)];
      [button setAutoresizingMask: NSViewMinXMargin | NSViewMaxYMargin];
      x -= METRICS_BUTTON_HORIZ_INTERSPACE;
    }
}

+ (void)placeAlternateButton:(NSButton *)button inView:(NSView *)view
{
  if ([button superview] != view)
    [view addSubview: button];
  [button setFrameOrigin: NSMakePoint(METRICS_CONTENT_SIDE_MARGIN,
                                      METRICS_CONTENT_BOTTOM_MARGIN)];
  [button setAutoresizingMask: NSViewMaxXMargin | NSViewMaxYMargin];
}

#pragma mark - Row Stacking

- (instancetype)initWithView:(NSView *)view
                        left:(CGFloat)left
                  labelWidth:(CGFloat)labelWidth
{
  self = [super init];
  if (self != nil)
    {
      /* Not retained: the layout is a short-lived builder and the view
       * outlives it. */
      _view = view;
      _placedViews = [NSMutableArray new];
      _left = left;
      _labelWidth = labelWidth;
      _labelsFillBackground = YES;
    }
  return self;
}

- (void)dealloc
{
  [_placedViews release];
  [super dealloc];
}

- (CGFloat)controlX
{
  if (_labelWidth > 0)
    return _left + _labelWidth + METRICS_SPACE_8;
  return _left;
}

- (CGFloat)height
{
  return -_cursor;
}

- (void)place:(NSView *)view
{
  [_view addSubview: view];
  [_placedViews addObject: view];
}

- (void)beginGroup
{
  if (_hasRows)
    _pendingSpacing = METRICS_SPACE_20;
}

- (void)placeRowWithLabel:(NSString *)label
                 controls:(NSArray *)controls
                        x:(CGFloat)x
                 isToggle:(BOOL)isToggle
{
  NSTextField *labelView = nil;
  CGFloat rowHeight = 0;
  if (label != nil)
    {
      labelView = [VEDialogLayout labelWithString: label];
      if (!_labelsFillBackground)
        [labelView setDrawsBackground: NO];
      rowHeight = NSHeight([labelView frame]);
    }
  for (NSView *control in controls)
    rowHeight = MAX(rowHeight, NSHeight([control frame]));

  CGFloat spacing = METRICS_SPACE_16;
  if (!_hasRows)
    spacing = 0;
  else if (_pendingSpacing > 0)
    spacing = _pendingSpacing;
  else if (isToggle && _lastRowWasToggle)
    spacing = METRICS_RADIO_BUTTON_LINE_SPACING - rowHeight;
  _cursor -= spacing + rowHeight;

  /* Views are added before they are moved.  Moving posts a frame change
   * notification, and ARC observers in the theme that fetch the view from
   * it make libobjc2's objc_retainAutoreleasedReturnValue consume the
   * view's pending autorelease when it is the newest one in the pool.  That
   * only frees the view if the pool is its sole owner, so the superview
   * must own it first.
   *
   * Centering each view on the tallest one keeps label and control text
   * on a common line whatever their individual heights. */
  if (labelView != nil)
    {
      CGFloat labelHeight = NSHeight([labelView frame]);
      [labelView setAlignment: NSRightTextAlignment];
      [self place: labelView];
      [labelView setFrame: NSMakeRect(_left,
        _cursor + floor((rowHeight - labelHeight) / 2),
        _labelWidth, labelHeight)];
    }

  NSView *previous = nil;
  for (NSView *control in controls)
    {
      if (previous != nil)
        x += (VEIsPlainLabel(previous) || VEIsPlainLabel(control))
             ? METRICS_SPACE_8 : METRICS_SPACE_12;
      NSSize size = [control frame].size;
      [self place: control];
      [control setFrameOrigin: NSMakePoint(x,
        _cursor + floor((rowHeight - size.height) / 2))];
      x += size.width;
      previous = control;
    }

  _hasRows = YES;
  _pendingSpacing = 0;
  _lastRowWasToggle = isToggle;
}

- (void)addCaption:(NSTextField *)caption
{
  [self placeRowWithLabel: nil controls: @[caption] x: _left isToggle: NO];
  _pendingSpacing = METRICS_SPACE_8;
}

- (void)addGroupTitle:(NSString *)title
{
  [self beginGroup];
  NSTextField *field = [VEDialogLayout groupTitleWithString: title];
  if (!_labelsFillBackground)
    {
      [field setDrawsBackground: NO];
    }
  [self addCaption: field];
}

- (void)addRowWithLabel:(NSString *)label controls:(NSArray *)controls
{
  [self placeRowWithLabel: label
                 controls: controls
                        x: [self controlX]
                 isToggle: NO];
}

- (void)addToggleRowWithLabel:(NSString *)label controls:(NSArray *)controls
{
  [self placeRowWithLabel: label
                 controls: controls
                        x: [self controlX]
                 isToggle: YES];
}

- (void)addFullWidthView:(NSView *)view
{
  [self placeRowWithLabel: nil controls: @[view] x: _left isToggle: NO];
}

- (void)moveToTop:(CGFloat)top
{
  for (NSView *view in _placedViews)
    {
      NSPoint origin = [view frame].origin;
      [view setFrameOrigin: NSMakePoint(origin.x, origin.y + top)];
    }
}

- (CGFloat)finishInWindow:(NSWindow *)window buttons:(NSArray *)buttons
{
  CGFloat contentWidth = NSWidth([[window contentView] frame]);
  CGFloat contentHeight = METRICS_CONTENT_TOP_MARGIN
                          + MAX([self height], _minimumHeight)
                          + METRICS_CONTENT_BOTTOM_MARGIN;
  if ([buttons count] > 0)
    {
      contentHeight += METRICS_SPACE_20 + METRICS_BUTTON_HEIGHT;
    }
  [window setContentSize: NSMakeSize(contentWidth, contentHeight)];
  [self moveToTop: contentHeight - METRICS_CONTENT_TOP_MARGIN];
  [VEDialogLayout placeButtons: buttons inView: [window contentView]];
  return contentHeight;
}

+ (NSInteger)runModal:(NSWindow *)panel
{
  [panel center];
  NSInteger result = [NSApp runModalForWindow: panel
                             relativeToWindow: [NSApp mainWindow]];
  [panel orderOut: nil];
  return result;
}

@end
