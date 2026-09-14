/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TransitionPicker.h"

#import "VETransitionModel.h"
#import "AppearanceMetrics.h"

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
  else if ([tid isEqualToString: VETransitionFadeToBlack])
    {
      NSRect leftRect = NSMakeRect(0, 0, midX, bounds.size.height);
      NSRect rightRect = NSMakeRect(midX, 0, midX, bounds.size.height);

      [[NSColor darkGrayColor] setFill];
      NSRectFill(leftRect);

      NSGradient *fade = [[NSGradient alloc] initWithColorsAndLocations:
        [[NSColor clearColor] colorWithAlphaComponent: 1.0], 0.0,
        [[NSColor blackColor] colorWithAlphaComponent: 1.0], 1.0,
        nil];
      [fade drawInRect: rightRect angle: 0.0];
      [fade release];
    }
  else if ([tid isEqualToString: VETransitionFadeFromBlack])
    {
      NSRect leftRect = NSMakeRect(0, 0, midX, bounds.size.height);
      NSRect rightRect = NSMakeRect(midX, 0, midX, bounds.size.height);

      [[NSColor darkGrayColor] setFill];
      NSRectFill(leftRect);

      NSGradient *fade = [[NSGradient alloc] initWithColorsAndLocations:
        [[NSColor blackColor] colorWithAlphaComponent: 1.0], 0.0,
        [[NSColor clearColor] colorWithAlphaComponent: 1.0], 1.0,
        nil];
      [fade drawInRect: rightRect angle: 0.0];
      [fade release];
    }
  else if ([tid isEqualToString: VETransitionFadeToWhite])
    {
      NSRect leftRect = NSMakeRect(0, 0, midX, bounds.size.height);
      NSRect rightRect = NSMakeRect(midX, 0, midX, bounds.size.height);

      [[NSColor darkGrayColor] setFill];
      NSRectFill(leftRect);

      NSGradient *fade = [[NSGradient alloc] initWithColorsAndLocations:
        [[NSColor clearColor] colorWithAlphaComponent: 1.0], 0.0,
        [[NSColor whiteColor] colorWithAlphaComponent: 1.0], 1.0,
        nil];
      [fade drawInRect: rightRect angle: 0.0];
      [fade release];
    }
  else if ([tid isEqualToString: VETransitionFadeFromWhite])
    {
      NSRect leftRect = NSMakeRect(0, 0, midX, bounds.size.height);
      NSRect rightRect = NSMakeRect(midX, 0, midX, bounds.size.height);

      [[NSColor darkGrayColor] setFill];
      NSRectFill(leftRect);

      NSGradient *fade = [[NSGradient alloc] initWithColorsAndLocations:
        [[NSColor whiteColor] colorWithAlphaComponent: 1.0], 0.0,
        [[NSColor clearColor] colorWithAlphaComponent: 1.0], 1.0,
        nil];
      [fade drawInRect: rightRect angle: 0.0];
      [fade release];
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
  else if ([tid isEqualToString: VETransitionSmoothDissolve])
    {
      NSRect leftRect = NSMakeRect(0, 0, midX, bounds.size.height);
      NSRect rightRect = NSMakeRect(midX, 0, midX, bounds.size.height);

      [[NSColor darkGrayColor] setFill];
      NSRectFill(leftRect);

      [[NSColor lightGrayColor] setFill];
      NSRectFill(rightRect);

      NSGradient *fade = [[NSGradient alloc] initWithColorsAndLocations:
        [[NSColor whiteColor] colorWithAlphaComponent: 0.3], 0.0,
        [[NSColor whiteColor] colorWithAlphaComponent: 0.7], 0.5,
        [[NSColor whiteColor] colorWithAlphaComponent: 0.3], 1.0,
        nil];
      [fade drawInRect: bounds angle: 0.0];
      [fade release];
    }
  else if ([tid isEqualToString: VETransitionAdditiveDissolve])
    {
      NSRect leftRect = NSMakeRect(0, 0, midX, bounds.size.height);
      NSRect rightRect = NSMakeRect(midX, 0, midX, bounds.size.height);

      [[NSColor darkGrayColor] setFill];
      NSRectFill(leftRect);

      [[NSColor lightGrayColor] setFill];
      NSRectFill(rightRect);

      NSGradient *glow = [[NSGradient alloc] initWithColorsAndLocations:
        [[NSColor yellowColor] colorWithAlphaComponent: 0.4], 0.0,
        [[NSColor whiteColor] colorWithAlphaComponent: 0.6], 0.5,
        [[NSColor yellowColor] colorWithAlphaComponent: 0.4], 1.0,
        nil];
      [glow drawInRect: bounds angle: 0.0];
      [glow release];
    }
  else if ([tid isEqualToString: VETransitionNonAddDissolve])
    {
      NSRect leftRect = NSMakeRect(0, 0, midX, bounds.size.height);
      NSRect rightRect = NSMakeRect(midX, 0, midX, bounds.size.height);

      [[NSColor darkGrayColor] setFill];
      NSRectFill(leftRect);

      [[NSColor lightGrayColor] setFill];
      NSRectFill(rightRect);

      NSGradient *screen = [[NSGradient alloc] initWithColorsAndLocations:
        [[NSColor whiteColor] colorWithAlphaComponent: 0.5], 0.0,
        [[NSColor darkGrayColor] colorWithAlphaComponent: 0.5], 1.0,
        nil];
      [screen drawInRect: bounds angle: 0.0];
      [screen release];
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
@property (nonatomic, retain) NSButton *cutButton;
@property (nonatomic, retain) NSButton *dissolveButton;
@property (nonatomic, retain) NSButton *fadeToBlackButton;
@property (nonatomic, retain) NSButton *fadeFromBlackButton;
@property (nonatomic, retain) NSButton *fadeToWhiteButton;
@property (nonatomic, retain) NSButton *fadeFromWhiteButton;
@property (nonatomic, retain) NSButton *wipeLeftButton;
@property (nonatomic, retain) NSButton *wipeRightButton;
@property (nonatomic, retain) NSButton *smoothDissolveButton;
@property (nonatomic, retain) NSButton *additiveDissolveButton;
@property (nonatomic, retain) NSButton *nonAddDissolveButton;
@property (nonatomic, retain) NSButton *randomDissolveButton;
@property (nonatomic, retain) NSSlider *durationSlider;
@property (nonatomic, retain) NSTextField *durationLabel;
@property (nonatomic, retain) NSTextField *durationValueLabel;
@property (nonatomic, retain) TransitionPreviewView *previewArea;
@property (nonatomic, retain) NSButton *okButton;
@property (nonatomic, retain) NSButton *cancelButton;
@property (nonatomic, retain) VETransitionModel *selectedTransition;
@property (nonatomic, retain) NSButton *selectedButton;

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
      _selectedTransition = [[VETransitionModel transitionWithID: VETransitionDissolve
                                             durationSeconds: 1.0] retain];
    }
  return self;
}

- (void)dealloc
{
  [_panel release];
  [_cutButton release];
  [_dissolveButton release];
  [_fadeToBlackButton release];
  [_fadeFromBlackButton release];
  [_fadeToWhiteButton release];
  [_fadeFromWhiteButton release];
  [_wipeLeftButton release];
  [_wipeRightButton release];
  [_smoothDissolveButton release];
  [_additiveDissolveButton release];
  [_nonAddDissolveButton release];
  [_randomDissolveButton release];
  [_durationSlider release];
  [_durationLabel release];
  [_durationValueLabel release];
  [_previewArea release];
  [_okButton release];
  [_cancelButton release];
  [_selectedTransition release];
  [_selectedButton release];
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

#pragma mark - Panel Building

- (void)buildPanel
{
  NSRect frame = NSMakeRect(0, 0, 400, 420);
  _panel = [[NSWindow alloc] initWithContentRect: frame
                                       styleMask: (NSTitledWindowMask
                                                  | NSClosableWindowMask
                                                  | NSMiniaturizableWindowMask)
                                         backing: NSBackingStoreBuffered
                                           defer: NO];
  [_panel setTitle: @"Transition"];
  [_panel setDelegate: self];

  NSView *content = _panel.contentView;
  CGFloat contentH = NSHeight([content bounds]);
  CGFloat y = contentH - METRICS_CONTENT_TOP_MARGIN - 18;
  CGFloat buttonW = 80;
  CGFloat buttonH = 50;
  CGFloat gap = METRICS_SPACE_8;

  NSTextField *label = [[NSTextField alloc] initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, 100, 18)];
  [label setStringValue: @"Transition Type"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  y -= buttonH + gap;

  CGFloat row1X = METRICS_CONTENT_SIDE_MARGIN;
  _cutButton = [self transitionButtonWithTitle: @"Cut"
                                transitionID: VETransitionCut
                                       frame: NSMakeRect(row1X, y, buttonW, buttonH)];
  [content addSubview: _cutButton];

  row1X += buttonW + gap;
  _dissolveButton = [self transitionButtonWithTitle: @"Dissolve"
                                      transitionID: VETransitionDissolve
                                             frame: NSMakeRect(row1X, y, buttonW, buttonH)];
  [content addSubview: _dissolveButton];

  row1X += buttonW + gap;
  _fadeToBlackButton = [self transitionButtonWithTitle: @"Fade Black"
                                         transitionID: VETransitionFadeToBlack
                                                frame: NSMakeRect(row1X, y, buttonW, buttonH)];
  [content addSubview: _fadeToBlackButton];

  y -= buttonH + gap;

  CGFloat row2X = METRICS_CONTENT_SIDE_MARGIN;
  _fadeFromBlackButton = [self transitionButtonWithTitle: @"From Black"
                                          transitionID: VETransitionFadeFromBlack
                                                 frame: NSMakeRect(row2X, y, buttonW, buttonH)];
  [content addSubview: _fadeFromBlackButton];

  row2X += buttonW + gap;
  _fadeToWhiteButton = [self transitionButtonWithTitle: @"Fade White"
                                        transitionID: VETransitionFadeToWhite
                                               frame: NSMakeRect(row2X, y, buttonW, buttonH)];
  [content addSubview: _fadeToWhiteButton];

  row2X += buttonW + gap;
  _fadeFromWhiteButton = [self transitionButtonWithTitle: @"From White"
                                         transitionID: VETransitionFadeFromWhite
                                                frame: NSMakeRect(row2X, y, buttonW, buttonH)];
  [content addSubview: _fadeFromWhiteButton];

  y -= buttonH + gap;

  CGFloat row3X = METRICS_CONTENT_SIDE_MARGIN;
  _wipeLeftButton = [self transitionButtonWithTitle: @"Wipe Left"
                                     transitionID: VETransitionWipeLeft
                                            frame: NSMakeRect(row3X, y, buttonW, buttonH)];
  [content addSubview: _wipeLeftButton];

  row3X += buttonW + gap;
  _wipeRightButton = [self transitionButtonWithTitle: @"Wipe Right"
                                      transitionID: VETransitionWipeRight
                                             frame: NSMakeRect(row3X, y, buttonW, buttonH)];
  [content addSubview: _wipeRightButton];

  row3X += buttonW + gap;
  _smoothDissolveButton = [self transitionButtonWithTitle: @"Smooth"
                                     transitionID: VETransitionSmoothDissolve
                                            frame: NSMakeRect(row3X, y, buttonW, buttonH)];
  [content addSubview: _smoothDissolveButton];

  y -= buttonH + gap;

  CGFloat row4X = METRICS_CONTENT_SIDE_MARGIN;
  _additiveDissolveButton = [self transitionButtonWithTitle: @"Additive"
                                      transitionID: VETransitionAdditiveDissolve
                                             frame: NSMakeRect(row4X, y, buttonW, buttonH)];
  [content addSubview: _additiveDissolveButton];

  row4X += buttonW + gap;
  _nonAddDissolveButton = [self transitionButtonWithTitle: @"NonAdd"
                                     transitionID: VETransitionNonAddDissolve
                                            frame: NSMakeRect(row4X, y, buttonW, buttonH)];
  [content addSubview: _nonAddDissolveButton];

  row4X += buttonW + gap;
  _randomDissolveButton = [self transitionButtonWithTitle: @"Random"
                                     transitionID: VETransitionRandomDissolve
                                            frame: NSMakeRect(row4X, y, buttonW, buttonH)];
  [content addSubview: _randomDissolveButton];

  y -= 40;

  _durationLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, 80, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [_durationLabel setStringValue: @"Duration:"];
  [_durationLabel setEditable: NO];
  [_durationLabel setBordered: NO];
  [content addSubview: _durationLabel];

  _durationSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(95, y, 200, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [_durationSlider setMinValue: 0.0];
  [_durationSlider setMaxValue: 5.0];
  [_durationSlider setDoubleValue: 1.0];
  [_durationSlider setTarget: self];
  [_durationSlider setAction: @selector(durationChanged:)];
  [content addSubview: _durationSlider];

  _durationValueLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(300, y, 80, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [_durationValueLabel setStringValue: @"1.0s"];
  [_durationValueLabel setEditable: NO];
  [_durationValueLabel setBordered: NO];
  [content addSubview: _durationValueLabel];

  y -= 100;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, 80, 18)];
  [label setStringValue: @"Preview"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  y -= 70;

  _previewArea = [[TransitionPreviewView alloc] initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, 400 - METRICS_CONTENT_SIDE_MARGIN * 2, 60)];
  [_previewArea setTransitionID: VETransitionDissolve];
  [content addSubview: _previewArea];

  y -= 10;

  _cancelButton = [[NSButton alloc] initWithFrame: NSMakeRect(400 - METRICS_CONTENT_SIDE_MARGIN - METRICS_BUTTON_MIN_WIDTH, METRICS_CONTENT_BOTTOM_MARGIN, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT + 8)];
  [_cancelButton setTitle: @"Cancel"];
  [_cancelButton setTarget: self];
  [_cancelButton setAction: @selector(cancelAction:)];
  [content addSubview: _cancelButton];

  _okButton = [[NSButton alloc] initWithFrame: NSMakeRect(400 - METRICS_CONTENT_SIDE_MARGIN - METRICS_BUTTON_MIN_WIDTH * 2 - METRICS_BUTTON_HORIZ_INTERSPACE, METRICS_CONTENT_BOTTOM_MARGIN, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT + 8)];
  [_okButton setTitle: @"OK"];
  [_okButton setTarget: self];
  [_okButton setAction: @selector(okAction:)];
  [content addSubview: _okButton];

  [self selectButton: _dissolveButton];
}

- (NSButton *)transitionButtonWithTitle:(NSString *)title
                           transitionID:(NSString *)transitionID
                                  frame:(NSRect)frame
{
  TransitionTypeButton *button = [[TransitionTypeButton alloc] initWithFrame: frame];
  [button setTitle: title];
  [button setButtonType: NSMomentaryPushInButton];
  [button setBezelStyle: NSRoundedBezelStyle];
  [button setTarget: self];
  [button setAction: @selector(transitionButtonClicked:)];
  button.transitionID = transitionID;
  return button;
}

#pragma mark - Actions

- (void)transitionButtonClicked:(id)sender
{
  TransitionTypeButton *button = (TransitionTypeButton *)sender;
  [self selectButton: button];
  [self updateTransitionFromSelection];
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
  [_durationValueLabel setStringValue: [NSString stringWithFormat: @"%.1fs", value]];
  _selectedTransition.durationSeconds = value;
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
