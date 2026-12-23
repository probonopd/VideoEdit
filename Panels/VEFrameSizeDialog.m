/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEFrameSizeDialog.h"
#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"

static const CGFloat kFieldWidth = 80.0;
static const CGFloat kTextWidth = 340.0;
static const NSInteger kSmallest = 64, kLargest = 8192;

@implementation VEFrameSizeDialog

@synthesize size = _size;
@synthesize widthField = _widthField;
@synthesize heightField = _heightField;
@synthesize okButton = _okButton;

- (NSTextField *)fieldWithNumber:(double)number
                         toolTip:(NSString *)toolTip
{
  NSTextField *field = [VEDialogLayout textFieldWithWidth: kFieldWidth];
  [field setIntegerValue: (NSInteger)number];
  [field setDelegate: self];
  [field setToolTip: toolTip];
  return field;
}

- (instancetype)initWithSize:(NSSize)size
{
  self = [super init];
  if (self == nil)
    return nil;
  _size = size;
  _panel = [[NSPanel alloc]
    initWithContentRect: NSMakeRect(0, 0, kTextWidth
                                    + 2 * METRICS_CONTENT_SIDE_MARGIN, 100)
              styleMask: NSTitledWindowMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  [_panel setTitle: _(@"Frame Size")];
  /* A window releases itself when closed; this one is owned here. */
  [_panel setReleasedWhenClosed: NO];

  VEDialogLayout *layout =
    [[VEDialogLayout alloc] initWithView: [_panel contentView]
                                    left: METRICS_CONTENT_SIDE_MARGIN
                              labelWidth: [VEDialogLayout widthOfLabels:
                                            @[ _(@"Width:"), _(@"Height:") ]]];
  _widthField = [[self fieldWithNumber: size.width
    toolTip: _(@"How many pixels the picture is wide")] retain];
  _heightField = [[self fieldWithNumber: size.height
    toolTip: _(@"How many pixels the picture is high")] retain];
  [layout addRowWithLabel: _(@"Width:")
                 controls: @[ _widthField,
                              [VEDialogLayout labelWithString: _(@"pixels")] ]];
  [layout addRowWithLabel: _(@"Height:")
                 controls: @[ _heightField,
                              [VEDialogLayout labelWithString: _(@"pixels")] ]];
  _problemLabel =
    [[VEDialogLayout valueLabelWithString: @"" width: kTextWidth] retain];
  [layout addFullWidthView: _problemLabel];

  _okButton = [[VEDialogLayout pushButtonWithTitle: _(@"OK")
                                            target: NSApp
                                            action: @selector(stopModal)] retain];
  [_okButton setKeyEquivalent: @"\r"];
  NSButton *cancel =
    [VEDialogLayout pushButtonWithTitle: _(@"Cancel")
                                 target: NSApp
                                 action: @selector(abortModal)];
  [cancel setKeyEquivalent: @"\e"];
  [layout finishInWindow: _panel buttons: @[ _okButton, cancel ]];
  [layout release];
  [_widthField setNextKeyView: _heightField];
  return self;
}

- (void)dealloc
{
  [_widthField setDelegate: nil];
  [_heightField setDelegate: nil];
  [_panel close];
  [_panel release];
  [_widthField release];
  [_heightField release];
  [_problemLabel release];
  [_okButton release];
  [super dealloc];
}

- (BOOL)runModal
{
  [_panel center];
  [_panel makeFirstResponder: _widthField];
  NSInteger result = [NSApp runModalForWindow: _panel];
  [_panel orderOut: nil];
  return result == NSRunStoppedResponse;
}

- (void)controlTextDidChange:(NSNotification *)notification
{
  (void)notification;
  BOOL inside = YES, even = YES;
  for (NSTextField *field in @[ _widthField, _heightField ])
    {
      NSInteger typed = [[field stringValue] integerValue];
      inside = inside && typed >= kSmallest && typed <= kLargest;
      even = even && typed % 2 == 0;
    }
  if (inside && even)
    _size = NSMakeSize([[_widthField stringValue] integerValue],
                       [[_heightField stringValue] integerValue]);
  [_okButton setEnabled: inside && even];
  [_problemLabel setStringValue: !inside
    ? [NSString stringWithFormat:
        _(@"Width and height can be from %ld to %ld pixels."),
        (long)kSmallest, (long)kLargest]
    : even ? @"" : _(@"Width and height have to be even numbers.")];
}

@end
