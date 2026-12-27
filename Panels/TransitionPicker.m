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
#import "VEClipFilters.h"

@interface TransitionTypeButton : NSButton
@property (nonatomic, copy) NSString *transitionID;
@end

@implementation TransitionTypeButton
@end

@interface TransitionPreviewView : NSView
@property (nonatomic, copy) NSString *transitionID;
@end

/* Three pictures of a film: before the transition, in the middle of it and
 * after it. The clips are the letters A and B, as in the terms A-roll and
 * B-roll. */
@implementation TransitionPreviewView

+ (void)drawClip:(NSString *)name inRect:(NSRect)rect
{
  BOOL first = [name isEqualToString: @"A"];
  [(first ? [NSColor colorWithCalibratedRed: 0.24 green: 0.42 blue: 0.70
                                      alpha: 1.0]
          : [NSColor colorWithCalibratedRed: 0.29 green: 0.58 blue: 0.33
                                      alpha: 1.0]) setFill];
  NSRectFill(rect);
  NSDictionary *look = @{
    NSFontAttributeName: METRICS_FONT_SYSTEM_BOLD_13,
    NSForegroundColorAttributeName: [NSColor whiteColor] };
  NSSize size = [name sizeWithAttributes: look];
  if (NSWidth(rect) > size.width && NSHeight(rect) > size.height)
    {
      [name drawAtPoint: NSMakePoint(NSMidX(rect) - size.width / 2.0,
                                     NSMidY(rect) - size.height / 2.0)
         withAttributes: look];
    }
}

/* Clip B in some parts of the frame, over what is there. */
+ (void)drawSecondClipOfFrame:(NSRect)frame inside:(NSBezierPath *)path
{
  [NSGraphicsContext saveGraphicsState];
  [path addClip];
  [self drawClip: @"B" inRect: frame];
  [NSGraphicsContext restoreGraphicsState];
}

- (void)drawMiddleInFrame:(NSRect)frame
{
  NSString *kind = _transitionID ?: VETransitionDissolve;
  Class view = [self class];
  VEMoveStart start;
  if ([kind isEqualToString: VETransitionFadeToBlack]
      || [kind isEqualToString: VETransitionFadeToWhite])
    {
      [([kind isEqualToString: VETransitionFadeToBlack]
          ? [NSColor blackColor] : [NSColor whiteColor]) setFill];
      NSRectFill(frame);
      return;
    }

  [view drawClip: @"A" inRect: frame];
  if ([kind isEqualToString: VETransitionDissolve])
    {
      [[[NSColor colorWithCalibratedRed: 0.29 green: 0.58 blue: 0.33
                                  alpha: 1.0] colorWithAlphaComponent: 0.5]
        setFill];
      NSRectFillUsingOperation(frame, NSCompositeSourceOver);
    }
  else if (VEMoveStartForTransition(kind, &start))
    {
      double half = VEEasedProgress(0.5);
      double width = start.width + (1.0 - start.width) * half;
      double height = start.height + (1.0 - start.height) * half;
      double left = start.x * (1.0 - half);
      double top = start.y * (1.0 - half);
      NSRect moved = NSMakeRect(
        NSMinX(frame) + left * NSWidth(frame),
        NSMaxY(frame) - (top + height) * NSHeight(frame),
        width * NSWidth(frame), height * NSHeight(frame));
      [view drawClip: @"B" inRect: moved];
    }
  else
    {
      BOOL half = ![kind isEqualToString: VETransitionRandomDissolve];
      BOOL toLeft = [kind isEqualToString: VETransitionWipeLeft];
      NSBezierPath *path = [NSBezierPath bezierPath];
      if (half)
        {
          NSRect part = frame;
          part.size.width = floor(NSWidth(frame) / 2.0);
          if (toLeft || [kind isEqualToString: VETransitionCut])
            {
              part.origin.x = NSMaxX(frame) - NSWidth(part);
            }
          [path appendBezierPathWithRect: part];
        }
      else
        {
          /* The same pattern at every drawing. */
          const CGFloat side = 6.0;
          unsigned int number = 12345;
          for (CGFloat y = NSMinY(frame); y < NSMaxY(frame); y += side)
            {
              for (CGFloat x = NSMinX(frame); x < NSMaxX(frame); x += side)
                {
                  number = number * 1103515245u + 12345u;
                  if ((number >> 16) & 1)
                    {
                      [path appendBezierPathWithRect: NSIntersectionRect(frame,
                        NSMakeRect(x, y, side, side))];
                    }
                }
            }
        }
      [view drawSecondClipOfFrame: frame inside: path];
    }
}

- (void)drawRect:(NSRect)dirtyRect
{
  (void)dirtyRect;
  NSRect bounds = [self bounds];
  CGFloat height = NSHeight(bounds);
  CGFloat width = floor(height * 16.0 / 9.0);
  CGFloat gap = floor((NSWidth(bounds) - 3.0 * width) / 2.0);
  for (int i = 0; i < 3; i++)
    {
      NSRect frame = NSMakeRect(i * (width + gap), 0.0, width, height);
      if (i == 1)
        {
          [self drawMiddleInFrame: frame];
        }
      else
        {
          [[self class] drawClip: i == 0 ? @"A" : @"B" inRect: frame];
        }
      [[NSColor darkGrayColor] setStroke];
      [NSBezierPath strokeRect: NSInsetRect(frame, 0.5, 0.5)];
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
  const CGFloat valueWidth = 44;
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
    [VENumberText stringWithFormat: @"%.1f s", 1.0]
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
  _borderValueLabel = [[VEDialogLayout valueLabelWithString: @"0 %"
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
  _okButton = [[VEDialogLayout pushButtonWithTitle: _(@"Apply")
                                            target: self
                                            action: @selector(okAction:)] retain];
  [_okButton setKeyEquivalent: @"\r"];

  [_okButton setToolTip: _(@"Put the chosen transition into the film")];
  [_durationSlider setToolTip: _(@"How long the transition takes")];
  [_borderSlider setToolTip:
    _(@"The width of a line along the edge, for transitions that have one")];
  [_previewArea setToolTip:
    _(@"Before, during and after the transition from clip A to clip B")];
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
  [_durationValueLabel setStringValue: [VENumberText stringWithFormat: @"%.1f s", value]];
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
    [NSString stringWithFormat: @"%.0f %%",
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
