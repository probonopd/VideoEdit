/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEDurationDialog.h"
#import "VEDialogLayout.h"
#import "VETimecode.h"
#import "AppearanceMetrics.h"

static const CGFloat kFieldWidth = 80.0;
static const CGFloat kTextWidth = 340.0;

@implementation VEDurationDialog

@synthesize seconds = _seconds;
@synthesize field = _field;
@synthesize okButton = _okButton;

- (instancetype)initWithSeconds:(double)seconds
                      clipCount:(NSUInteger)clipCount
                        minimum:(double)minimum
                        maximum:(double)maximum
                            fps:(double)fps
{
  self = [super init];
  if (self == nil)
    return nil;
  _seconds = seconds;
  _minimum = minimum;
  _maximum = maximum;
  _fps = fps;

  _panel = [[NSPanel alloc]
    initWithContentRect: NSMakeRect(0, 0, kTextWidth
                                    + 2 * METRICS_CONTENT_SIDE_MARGIN, 100)
              styleMask: NSTitledWindowMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  [_panel setTitle: _(@"Duration")];
  /* A window releases itself when closed; this one is owned here. */
  [_panel setReleasedWhenClosed: NO];

  VEDialogLayout *layout =
    [[VEDialogLayout alloc] initWithView: [_panel contentView]
                                    left: METRICS_CONTENT_SIDE_MARGIN
                              labelWidth: [VEDialogLayout widthOfLabels:
                                            @[ _(@"Duration:") ]]];
  _field = [[VEDialogLayout textFieldWithWidth: kFieldWidth] retain];
  [_field setStringValue:
    [NSString stringWithFormat: @"%g", round(seconds * 1000.0) / 1000.0]];
  [_field setDelegate: self];
  [_field setToolTip: _(@"Seconds, or minutes and seconds as 1:30")];
  NSString *unit = clipCount == 1 ? _(@"seconds")
    : [NSString stringWithFormat: _(@"seconds for each of %lu clips"),
                (unsigned long)clipCount];
  [layout addRowWithLabel: _(@"Duration:")
                 controls: @[ _field, [VEDialogLayout labelWithString: unit] ]];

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
  return self;
}

- (void)dealloc
{
  [_field setDelegate: nil];
  [_panel close];
  [_panel release];
  [_field release];
  [_problemLabel release];
  [_okButton release];
  [super dealloc];
}

- (BOOL)runModal
{
  [_panel center];
  [_panel makeFirstResponder: _field];
  NSInteger result = [NSApp runModalForWindow: _panel];
  [_panel orderOut: nil];
  return result == NSRunStoppedResponse;
}

/* A comma for the decimal point is what many keyboards offer. */
- (void)controlTextDidChange:(NSNotification *)notification
{
  (void)notification;
  NSString *text = [[_field stringValue]
    stringByReplacingOccurrencesOfString: @"," withString: @"."];
  double typed = [VETimecode secondsFromString: text fps: _fps];
  BOOL usable = typed >= _minimum && typed <= _maximum;
  if (usable)
    _seconds = typed;
  [_okButton setEnabled: usable];
  [_problemLabel setStringValue: usable ? @""
    : [NSString stringWithFormat:
        _(@"The duration can be from %g to %g seconds."),
        _minimum, _maximum]];
}

@end
