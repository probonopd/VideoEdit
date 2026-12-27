/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TransitionPicker.h"
#import "VEHexColor.h"
#import "VEGlossary.h"

#import "VETransitionModel.h"
#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"
#import "VENumberText.h"

@interface TransitionTypeButton : NSButton
@property (nonatomic, copy) NSString *transitionID;
@end

@implementation TransitionTypeButton
@end

@interface TransitionPreviewView : NSView
@property (nonatomic, copy) NSString *transitionID;
@end

@implementation TransitionPreviewView

- (void)drawRect:(NSRect)dirtyRect
{
  (void)dirtyRect;
  NSRect bounds = [self bounds];

  [[NSColor blackColor] setFill];
  NSRectFill(bounds);

  CGFloat midX = NSMidX(bounds);

  NSString *tid = _transitionID ?: VETransitionDissolve;

  if ([tid isEqualToString: VETransitionCut])
    {
      NSRect leftRect = NSMakeRect(0, 0, midX, bounds.size.height);
      NSRect rightRect = NSMakeRect(midX, 0, midX, bounds.size.height);

      [[NSColor darkGrayColor] setFill];
      NSRectFill(leftRect);

      [[NSColor lightGrayColor] setFill];
      NSRectFill(rightRect);

      [[NSColor blackColor] setStroke];
      NSBezierPath *line = [NSBezierPath bezierPath];
      [line moveToPoint: NSMakePoint(midX, 0)];
      [line lineToPoint: NSMakePoint(midX, bounds.size.height)];
      [line stroke];
    }
  else if ([tid isEqualToString: VETransitionDissolve])
    {
      NSRect leftRect = NSMakeRect(0, 0, midX, bounds.size.height);
      NSRect rightRect = NSMakeRect(midX, 0, midX, bounds.size.height);

      [[NSColor darkGrayColor] setFill];
      NSRectFill(leftRect);

      [[NSColor lightGrayColor] setFill];
      NSRectFill(rightRect);

      NSGradient *fade = [[NSGradient alloc] initWithColorsAndLocations:
        [[NSColor whiteColor] colorWithAlphaComponent: 0.5], 0.0,
        [[NSColor clearColor] colorWithAlphaComponent: 0.5], 1.0,
        nil];
      [fade drawInRect: rightRect angle: 0.0];
      [fade release];
    }
  else if ([tid isEqualToString: VETransitionFadeToBlack]
           || [tid isEqualToString: VETransitionFadeToWhite])
    {
      /* a dip: the first clip fades into the colour, the next out of it */
      NSColor *colour = [tid isEqualToString: VETransitionFadeToBlack]
        ? [NSColor blackColor] : [NSColor whiteColor];
      NSRect leftRect = NSMakeRect(0, 0, midX, bounds.size.height);
      NSRect rightRect = NSMakeRect(midX, 0, midX, bounds.size.height);
      NSGradient *into = [[NSGradient alloc]
        initWithStartingColor: [NSColor darkGrayColor] endingColor: colour];
      [into drawInRect: leftRect angle: 0.0];
      [into release];
      NSGradient *outOf = [[NSGradient alloc]
        initWithStartingColor: colour endingColor: [NSColor lightGrayColor]];
      [outOf drawInRect: rightRect angle: 0.0];
      [outOf release];
    }
  else if ([tid isEqualToString: VETransitionWipeLeft])
    {
      NSRect leftRect = NSMakeRect(0, 0, midX, bounds.size.height);

      [[NSColor lightGrayColor] setFill];
      NSRectFill(bounds);

      [[NSColor darkGrayColor] setFill];
      NSRectFill(leftRect);

      NSBezierPath *line = [NSBezierPath bezierPath];
      [line moveToPoint: NSMakePoint(midX, 0)];
      [line lineToPoint: NSMakePoint(midX, bounds.size.height)];
      [[NSColor blackColor] setStroke];
      [line setLineWidth: 2.0];
      [line stroke];
    }
  else if ([tid isEqualToString: VETransitionWipeRight])
    {
      NSRect rightRect = NSMakeRect(midX, 0, midX, bounds.size.height);

      [[NSColor lightGrayColor] setFill];
      NSRectFill(bounds);

      [[NSColor darkGrayColor] setFill];
      NSRectFill(rightRect);

      NSBezierPath *line = [NSBezierPath bezierPath];
      [line moveToPoint: NSMakePoint(midX, 0)];
      [line lineToPoint: NSMakePoint(midX, bounds.size.height)];
      [[NSColor blackColor] setStroke];
      [line setLineWidth: 2.0];
      [line stroke];
    }
  else if ([tid isEqualToString: VETransitionRandomDissolve])
    {
      NSRect leftRect = NSMakeRect(0, 0, midX, bounds.size.height);
      NSRect rightRect = NSMakeRect(midX, 0, midX, bounds.size.height);

      [[NSColor darkGrayColor] setFill];
      NSRectFill(leftRect);

      [[NSColor lightGrayColor] setFill];
      NSRectFill(rightRect);

      srand(12345);
      for (int i = 0; i < 20; i++)
        {
          CGFloat sx = (CGFloat)rand() / RAND_MAX * bounds.size.width;
          CGFloat sy = (CGFloat)rand() / RAND_MAX * bounds.size.height;
          CGFloat sr = 5.0 + (CGFloat)rand() / RAND_MAX * 15.0;
          NSRect speck = NSMakeRect(sx - sr/2, sy - sr/2, sr, sr);
          [[[NSColor whiteColor] colorWithAlphaComponent: 0.3 + (CGFloat)rand() / RAND_MAX * 0.4] setFill];
          NSRectFill(speck);
        }
    }
}

@end

@interface TransitionPicker () <NSWindowDelegate>

@property (nonatomic, retain) NSWindow *panel;
@property (nonatomic, retain) NSTextField *placeLabel;
@property (nonatomic, retain) NSButton *allCutsBox;
@property (nonatomic, retain) NSSlider *durationSlider;
@property (nonatomic, retain) NSTextField *durationValueLabel;
@property (nonatomic, retain) NSSlider *borderSlider;
@property (nonatomic, retain) NSTextField *borderValueLabel;
@property (nonatomic, retain) NSColorWell *borderColorWell;
@property (nonatomic, retain) TransitionPreviewView *previewArea;
@property (nonatomic, retain) NSButton *okButton;
@property (nonatomic, retain) NSButton *cancelButton;
@property (nonatomic, retain) VETransitionModel *selectedTransition;
/* Owned by the tile grid in the panel. */
@property (nonatomic, assign) NSButton *selectedButton;

@end

@implementation TransitionPicker

+ (instancetype)sharedPicker
{
  static TransitionPicker *shared = nil;
  if (shared == nil)
    shared = [[TransitionPicker alloc] init];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      /* transitionWithID:durationSeconds: already returns an owned object */
      _selectedTransition = [VETransitionModel transitionWithID: VETransitionDissolve
                                               durationSeconds: 1.0];
    }
  return self;
}

- (void)dealloc
{
  [_panel release];
  [_placeLabel release];
  [_allCutsBox release];
  [_placeDescription release];
  [_durationSlider release];
  [_durationValueLabel release];
  [_borderSlider release];
  [_borderValueLabel release];
  [_borderColorWell release];
  [_previewArea release];
  [_okButton release];
  [_cancelButton release];
  [_selectedTransition release];
  [super dealloc];
}

#pragma mark - Public API

- (void)showTransitionPicker
{
  [self showTransitionPickerAtPoint: NSZeroPoint];
}

- (void)showTransitionPickerAtPoint:(NSPoint)point
{
  if (_panel == nil)
    [self buildPanel];
  [_placeLabel setStringValue: _placeDescription ?: @""];
  [_placeLabel setToolTip: _placeDescription];
  [_allCutsBox setState: NSOffState];
  [_allCutsBox setEnabled: _numberOfCuts > 0];

  if (point.x != 0 || point.y != 0)
    {
      [_panel setFrameOrigin: point];
    }
  else
    {
      [_panel center];
    }

  [_panel makeKeyAndOrderFront: nil];
}

- (void)close
{
  [_panel close];
}

- (BOOL)atAllCuts
{
  return [_allCutsBox state] == NSOnState;
}

#pragma mark - Panel Building

- (void)buildPanel
{
  /* Three tiles per row show every name in full, also in German; the
   * tiles are taller than push buttons so they read as a palette. */
  const NSUInteger tilesPerRow = 3;
  const CGFloat tileHeight = 36;
  const CGFloat previewHeight = 60;
  const CGFloat sliderWidth = 200;
  const CGFloat valueWidth = 40;
  const CGFloat contentWidth = METRICS_ALERT_MIN_WIDTH;
  const CGFloat innerWidth = contentWidth - METRICS_CONTENT_SIDE_MARGIN * 2;
  NSMutableArray *tiles = [NSMutableArray array];
  for (NSString *offered in [VETransitionModel offeredTransitionIDs])
    [tiles addObject: @[ _([VETransitionModel displayNameForTransitionID: offered]),
                         offered ]];

  _panel = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, contentWidth, previewHeight)
                                       styleMask: (NSTitledWindowMask
                                                  | NSClosableWindowMask
                                                  | NSMiniaturizableWindowMask)
                                         backing: NSBackingStoreBuffered
                                           defer: NO];
  [_panel setTitle: _(@"Transition")];
  [_panel setDelegate: self];
  /* The picker is shown again later; closing must not free its window. */
  [_panel setReleasedWhenClosed: NO];

  NSView *content = _panel.contentView;
  NSString *durationTitle = _(@"Duration:");
  NSString *borderTitle = _(@"Border:");
  NSString *borderColorTitle = _(@"Border Color:");
  VEDialogLayout *layout = [[VEDialogLayout alloc]
    initWithView: content
            left: METRICS_CONTENT_SIDE_MARGIN
      labelWidth: [VEDialogLayout widthOfLabels: @[durationTitle, borderTitle,
                                                   borderColorTitle]]];
  _placeLabel = [[VEDialogLayout valueLabelWithString: @""
                                                width: innerWidth] retain];
  [[_placeLabel cell] setLineBreakMode: NSLineBreakByTruncatingMiddle];
  [layout addFullWidthView: _placeLabel];
  _allCutsBox = [[VEDialogLayout checkboxWithTitle: _(@"At all cuts of the film")
                                            target: nil
                                            action: NULL] retain];
  [_allCutsBox setToolTip:
    _(@"The same transition between all clips of the storyline")];
  [layout addFullWidthView: _allCutsBox];

  [layout addGroupTitle: _(@"Transition Type")];

  /* Bevel buttons in a palette sit 8px apart. */
  const CGFloat gap = METRICS_SPACE_8;
  NSUInteger rows = ([tiles count] + tilesPerRow - 1) / tilesPerRow;
  CGFloat tileWidth = floor((innerWidth - gap * (tilesPerRow - 1)) / tilesPerRow);
  CGFloat gridHeight = rows * tileHeight + (rows - 1) * gap;
  NSView *grid = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, innerWidth, gridHeight)];
  NSButton *initialTile = nil;
  for (NSUInteger i = 0; i < [tiles count]; i++)
    {
      NSUInteger row = i / tilesPerRow;
      NSUInteger column = i % tilesPerRow;
      NSString *transitionID = tiles[i][1];
      NSRect frame = NSMakeRect(column * (tileWidth + gap),
                                gridHeight - (row + 1) * tileHeight - row * gap,
                                tileWidth, tileHeight);
      NSButton *tile = [self transitionButtonWithTitle: tiles[i][0]
                                          transitionID: transitionID
                                                 frame: frame];
      [grid addSubview: tile];
      if ([transitionID isEqualToString: VETransitionDissolve])
        initialTile = tile;
    }
  [layout addFullWidthView: grid];
  [grid release];

  [layout beginGroup];
  _durationSlider = [[VEDialogLayout sliderWithWidth: sliderWidth
                                            minValue: 0.1
                                            maxValue: 5.0] retain];
  [_durationSlider setDoubleValue: 1.0];
  [_durationSlider setTarget: self];
  [_durationSlider setAction: @selector(durationChanged:)];
  _durationValueLabel = [[VEDialogLayout valueLabelWithString:
    [VENumberText stringWithFormat: @"%.1fs", 1.0]
                                                        width: valueWidth] retain];
  [layout addRowWithLabel: durationTitle
                 controls: @[_durationSlider, _durationValueLabel]];

  /* Only the moves draw a border, so the row is there for every
   * transition but answers only for those. */
  _borderSlider = [[VEDialogLayout sliderWithWidth: sliderWidth
                                          minValue: 0.0
                                          maxValue: 0.25] retain];
  [_borderSlider setTarget: self];
  [_borderSlider setAction: @selector(borderWidthChanged:)];
  _borderValueLabel = [[VEDialogLayout valueLabelWithString: @"0%"
                                                      width: valueWidth] retain];
  [layout addRowWithLabel: borderTitle
                 controls: @[_borderSlider, _borderValueLabel]];
  _borderColorWell = [[NSColorWell alloc]
    initWithFrame: NSMakeRect(0, 0, 60, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [_borderColorWell setTarget: self];
  [_borderColorWell setAction: @selector(borderColorChanged:)];
  [layout addRowWithLabel: borderColorTitle controls: @[_borderColorWell]];

  [layout beginGroup];
  _previewArea = [[TransitionPreviewView alloc]
    initWithFrame: NSMakeRect(0, 0, innerWidth, previewHeight)];
  [_previewArea setTransitionID: VETransitionDissolve];
  [layout addFullWidthView: _previewArea];

  _cancelButton = [[VEDialogLayout pushButtonWithTitle: _(@"Cancel")
                                                target: self
                                                action: @selector(cancelAction:)] retain];
  [_cancelButton setKeyEquivalent: @"\e"];
  _okButton = [[VEDialogLayout pushButtonWithTitle: _(@"OK")
                                            target: self
                                            action: @selector(okAction:)] retain];
  [_okButton setKeyEquivalent: @"\r"];

  [_durationSlider setToolTip: _(@"How long the transition takes")];
  [_borderSlider setToolTip:
    _(@"The width of a line along the edge, for transitions that have one")];
  [_borderColorWell setToolTip: _(@"The color of that line")];
  [layout finishInWindow: _panel buttons: @[_okButton, _cancelButton]];
  [layout release];

  [self selectButton: initialTile];
  [self showBorderOfSelection];
}

- (NSButton *)transitionButtonWithTitle:(NSString *)title
                           transitionID:(NSString *)transitionID
                                  frame:(NSRect)frame
{
  TransitionTypeButton *button = [[TransitionTypeButton alloc] initWithFrame: frame];
  /* "Cut" alone is the menu command that takes something away. */
  if ([transitionID isEqualToString: VETransitionCut])
    title = _(@"Hard Cut");
  [button setTitle: title];
  [button setToolTip: [VEGlossary explanationOfTerm: title]];
  /* On/off bevel tiles keep the chosen transition visibly selected. */
  [button setButtonType: NSPushOnPushOffButton];
  [button setBezelStyle: NSRegularSquareBezelStyle];
  [button setTarget: self];
  [button setAction: @selector(transitionButtonClicked:)];
  button.transitionID = transitionID;
  return [button autorelease];
}

#pragma mark - Actions

- (void)transitionButtonClicked:(id)sender
{
  TransitionTypeButton *button = (TransitionTypeButton *)sender;
  [self selectButton: button];
  [self updateTransitionFromSelection];
  [self showBorderOfSelection];
  [_previewArea setTransitionID: _selectedTransition.transitionID];
  [_previewArea setNeedsDisplay: YES];
}

- (void)selectButton:(NSButton *)button
{
  if (_selectedButton != nil)
    [_selectedButton setState: NSOffState];

  _selectedButton = button;
  [_selectedButton setState: NSOnState];
}

- (void)durationChanged:(id)sender
{
  double value = [(NSSlider *)sender doubleValue];
  [_durationValueLabel setStringValue: [VENumberText stringWithFormat: @"%.1fs", value]];
  _selectedTransition.durationSeconds = value;
}

- (void)borderWidthChanged:(id)sender
{
  _selectedTransition.borderWidth = [(NSSlider *)sender doubleValue];
  [self showBorderOfSelection];
}

- (void)borderColorChanged:(id)sender
{
  _selectedTransition.borderColorHex =
    VEHexStringFromColor([(NSColorWell *)sender color]);
}

/* The border row follows the transition: it is the one the chosen
 * transition carries, and it answers only where a border is drawn. */
- (void)showBorderOfSelection
{
  BOOL isMove = [VETransitionModel
                  isMoveTransitionID: _selectedTransition.transitionID];
  [_borderSlider setEnabled: isMove];
  [_borderColorWell setEnabled: isMove];
  [_borderSlider setDoubleValue: _selectedTransition.borderWidth];
  [_borderValueLabel setStringValue:
    [NSString stringWithFormat: @"%.0f%%",
              _selectedTransition.borderWidth * 100.0]];
  NSColor *colour =
    VEColorFromHexString(_selectedTransition.borderColorHex);
  [_borderColorWell setColor: colour ?: [NSColor whiteColor]];
}

- (void)updateTransitionFromSelection
{
  if (_selectedButton == nil)
    return;

  if ([_selectedButton isKindOfClass: [TransitionTypeButton class]])
    {
      TransitionTypeButton *ttb = (TransitionTypeButton *)_selectedButton;
      _selectedTransition.transitionID = ttb.transitionID;
    }
}

- (void)okAction:(id)sender
{
  (void)sender;
  if ([_delegate respondsToSelector: @selector(transitionPickerDidSelectTransition:)])
    [_delegate transitionPickerDidSelectTransition: _selectedTransition];
  [_panel close];
}

- (void)cancelAction:(id)sender
{
  (void)sender;
  if ([_delegate respondsToSelector: @selector(transitionPickerDidCancel)])
    [_delegate transitionPickerDidCancel];
  [_panel close];
}

#pragma mark - NSWindowDelegate

- (BOOL)windowShouldClose:(id)window
{
  (void)window;
  return YES;
}

@end
