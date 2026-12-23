/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeedDialog.h"
#import "VEDialogLayout.h"
#import "VETimecode.h"
#import "AppearanceMetrics.h"

static const CGFloat kFieldWidth = 80.0;
static const CGFloat kTextWidth = 340.0;

/* Up to three decimals, without the zeros at the end. */
static NSString *ShortNumber(double value)
{
  NSString *text = [NSString stringWithFormat: @"%.3f", value];
  while ([text hasSuffix: @"0"])
    text = [text substringToIndex: [text length] - 1];
  if ([text hasSuffix: @"."])
    text = [text substringToIndex: [text length] - 1];
  return text;
}

@implementation VESpeedDialog

@synthesize speed = _speed;
@synthesize speedField = _speedField;
@synthesize durationField = _durationField;
@synthesize okButton = _okButton;

- (instancetype)initWithSpeed:(double)speed
                   keepsPitch:(BOOL)keepsPitch
                sourceSeconds:(double)sourceSeconds
                    clipCount:(NSUInteger)clipCount
                 minimumSpeed:(double)minimumSpeed
                 maximumSpeed:(double)maximumSpeed
                          fps:(double)fps
{
  self = [super init];
  if (self == nil)
    return nil;
  _speed = speed;
  _sourceSeconds = sourceSeconds;
  _minimumSpeed = minimumSpeed;
  _maximumSpeed = maximumSpeed;
  _fps = fps;

  _panel = [[NSPanel alloc]
    initWithContentRect: NSMakeRect(0, 0, kTextWidth
                                    + 2 * METRICS_CONTENT_SIDE_MARGIN, 100)
              styleMask: NSTitledWindowMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  [_panel setTitle: _(@"Speed")];
  /* A window releases itself when closed; this one is owned here. */
  [_panel setReleasedWhenClosed: NO];

  CGFloat labelWidth =
    [VEDialogLayout widthOfLabels: @[ _(@"Speed:"), _(@"New duration:") ]];
  VEDialogLayout *layout =
    [[VEDialogLayout alloc] initWithView: [_panel contentView]
                                    left: METRICS_CONTENT_SIDE_MARGIN
                              labelWidth: labelWidth];

  _speedField = [[VEDialogLayout textFieldWithWidth: kFieldWidth] retain];
  [_speedField setStringValue: ShortNumber(speed)];
  [_speedField setDelegate: self];
  [_speedField setToolTip:
    _(@"1 is normal, 2 twice as fast, 0.5 half as fast")];
  [layout addRowWithLabel: _(@"Speed:")
                 controls: @[ _speedField,
                              [VEDialogLayout labelWithString: _(@"times")] ]];

  _durationField = [[VEDialogLayout textFieldWithWidth: kFieldWidth] retain];
  [_durationField setStringValue: ShortNumber(sourceSeconds / speed)];
  [_durationField setDelegate: self];
  [_durationField setToolTip: _(@"Seconds, or minutes and seconds as 1:30")];
  NSString *unit = clipCount == 1 ? _(@"seconds")
    : [NSString stringWithFormat: _(@"seconds for all %lu clips"),
                (unsigned long)clipCount];
  [layout addRowWithLabel: _(@"New duration:")
                 controls: @[ _durationField,
                              [VEDialogLayout labelWithString: unit] ]];

  _keepsPitchBox = [[VEDialogLayout checkboxWithTitle: _(@"Keep Pitch")
                                               target: nil
                                               action: NULL] retain];
  [_keepsPitchBox setState: keepsPitch ? NSOnState : NSOffState];
  [_keepsPitchBox setToolTip:
    _(@"Time stretching: voices and music keep their pitch instead of getting "
      @"higher when faster or lower when slower")];
  [layout addToggleRowWithLabel: nil controls: @[ _keepsPitchBox ]];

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
  [_speedField setDelegate: nil];
  [_durationField setDelegate: nil];
  [_panel close];
  [_panel release];
  [_speedField release];
  [_durationField release];
  [_problemLabel release];
  [_keepsPitchBox release];
  [_okButton release];
  [super dealloc];
}

- (BOOL)keepsPitch
{
  return [_keepsPitchBox state] == NSOnState;
}

- (BOOL)runModal
{
  [_panel center];
  [_panel makeFirstResponder: _speedField];
  NSInteger result = [NSApp runModalForWindow: _panel];
  [_panel orderOut: nil];
  return result == NSRunStoppedResponse;
}

/* A comma for the decimal point is what many keyboards offer, and "2x" is
 * how the menu writes it. Negative for anything that is no number. */
- (double)numberFromField:(NSTextField *)field
{
  NSString *text = [[field stringValue]
    stringByReplacingOccurrencesOfString: @"," withString: @"."];
  if (field == _speedField)
    text = [text stringByReplacingOccurrencesOfString: @"x" withString: @""];
  return [VETimecode secondsFromString: text fps: _fps];
}

- (void)controlTextDidChange:(NSNotification *)notification
{
  NSTextField *field = [notification object];
  double typed = [self numberFromField: field];
  double speed = 0.0;
  if (typed > 0.0)
    speed = field == _speedField ? typed : _sourceSeconds / typed;

  BOOL usable = speed >= _minimumSpeed - 1e-9 && speed <= _maximumSpeed + 1e-9;
  if (usable)
    _speed = MIN(MAX(speed, _minimumSpeed), _maximumSpeed);
  if (field == _speedField)
    [_durationField setStringValue:
      speed > 0.0 ? ShortNumber(_sourceSeconds / speed) : @""];
  else
    [_speedField setStringValue: speed > 0.0 ? ShortNumber(speed) : @""];
  [_okButton setEnabled: usable];
  [_problemLabel setStringValue: usable ? @""
    : [NSString stringWithFormat: _(@"The speed can be from %g to %g."),
                _minimumSpeed, _maximumSpeed]];
}

@end
