/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Numbers in the interface: with the decimal separator of its language,
 * typed with a comma or a point, and selected as a whole by a double click.
 * What is saved keeps the point. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "ExportPanel.h"
#import "VEApplication.h"
#import "VEClip.h"
#import "VEDialogLayout.h"
#import "VEDurationDialog.h"
#import "VEInspectorRow.h"
#import "VENumberText.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VESpeedDialog.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#include <unistd.h>

@interface VETimelineView (Tested)
- (NSString *)speedBadgeForClip:(VEClip *)clip;
@end

static void type(NSTextField *field, NSString *text)
{
  [field setStringValue: text];
  [(id)[field delegate] controlTextDidChange:
    [NSNotification notificationWithName: NSControlTextDidChangeNotification
                                  object: field]];
}

static NSEvent *mouse(NSEventType type, NSWindow *window, NSPoint place,
                      int clicks)
{
  return [NSEvent mouseEventWithType: type location: place modifierFlags: 0
                           timestamp: 0 windowNumber: [window windowNumber]
                             context: [window graphicsContext] eventNumber: 0
                          clickCount: clicks pressure: 0];
}

/* What is selected after a double click so many points from the left. */
static NSString *doubleClicked(NSTextField *field, CGFloat x)
{
  NSWindow *window = [field window];
  NSPoint place = [field convertPoint:
    NSMakePoint(x, NSMidY([field bounds])) toView: nil];
  for (int clicks = 1; clicks <= 2; clicks++)
    {
      [NSApp postEvent: mouse(NSLeftMouseUp, window, place, clicks)
               atStart: NO];
      [NSApp sendEvent: mouse(NSLeftMouseDown, window, place, clicks)];
    }
  NSText *editor = [field currentEditor];
  return [[editor string] substringWithRange: [editor selectedRange]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [VEApplication sharedApplication];
  [VENumberText setDecimalSeparator: @","];

  VESpeedDialog *speed = [[[VESpeedDialog alloc] initWithSpeed: 1.5
    keepsPitch: YES sourceSeconds: 4.5 clipCount: 1 minimumSpeed: 0.25
    maximumSpeed: 8.0 fps: 25.0] autorelease];
  PASS_EQUAL([speed.speedField stringValue], @"1,5",
             "Speed shows a decimal comma");
  for (NSString *text in @[ @"2,5", @"2.5", @"2,5x" ])
    {
      type(speed.speedField, text);
      PASS(speed.speed == 2.5 && [speed.okButton isEnabled],
           "and takes %s", [text UTF8String]);
    }
  PASS_EQUAL([speed.durationField stringValue], @"1,8",
             "the duration follows with one");

  VEDurationDialog *duration = [[[VEDurationDialog alloc]
    initWithSeconds: 3.25 clipCount: 1 minimum: 0.1 maximum: 9.0 fps: 25.0]
      autorelease];
  PASS_EQUAL([duration.field stringValue], @"3,25", "Duration shows one");
  type(duration.field, @"4,75");
  PASS(duration.seconds == 4.75, "and takes it");
  type(duration.field, @"5.75");
  PASS(duration.seconds == 5.75, "or the point");

  /* --- the inspector --- */
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(100, 100, 320, 200)
              styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered
                  defer: NO];
  VEInspectorRow *row =
    [VEInspectorRow rowWithIdentifier: @"gain" kind: VEInspectorRowNumber
                                label: @"Gain:"];
  row.minimum = row.lowest = -20.0;
  row.maximum = row.highest = 20.0;
  row.format = @"%.1f dB";
  [row buildControlsInView: [window contentView] target: nil
               valueAction: NULL buttonAction: NULL];
  [row layoutBelow: 180.0 left: 10.0 width: 300.0 labelWidth: 60.0];
  [row showValue: @-6.5 exceptIn: nil];
  PASS_EQUAL([row.field stringValue], @"-6,5 dB",
             "the inspector shows one");
  [row.slider setDoubleValue: 2.3];
  PASS_EQUAL([row valueFromControl: row.slider], @2.3,
             "its slider keeps the decimals");
  for (NSString *text in @[ @"-3,5 dB", @"-3.5", @"-3,5" ])
    {
      [row.field setStringValue: text];
      PASS_EQUAL([row valueFromControl: row.field], @-3.5,
                 "and %s can be typed", [text UTF8String]);
    }
  [row showValue: @-0.01 exceptIn: nil];
  PASS_EQUAL([row.field stringValue], @"0,0 dB", "nothing has no sign");

  /* --- the badge in the timeline --- */
  VETimelineView *timeline =
    [[[VETimelineView alloc] initWithFrame: NSMakeRect(0, 0, 400, 200)]
      autorelease];
  VEClip *clip = [[VEClip clipWithAssetID: @"a"] autorelease];
  clip.speed = 1.5;
  PASS_EQUAL([timeline speedBadgeForClip: clip], @"1,5x",
             "the badge on the clip has one");

  /* --- what is saved --- */
  VEProject *project = [[VEProject new] autorelease];
  [project.timeline appendClipsToMain: @[ clip ]];
  project.settings.fps = 29.97;
  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-numbers-%d.veproject", (int)getpid()]];
  PASS([project writeToURL: [NSURL fileURLWithPath: path] error: NULL],
       "the project is written");
  VEProject *read =
    [[VEProject projectWithURL: [NSURL fileURLWithPath: path] error: NULL]
      autorelease];
  PASS(read.settings.fps == 29.97
       && [[read.timeline.mainTrack.clips firstObject] speed] == 1.5,
       "and reads back the same, whatever the interface shows");
  [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];

  /* --- a double click --- */
  [window makeKeyAndOrderFront: nil];
  NSTextField *field = [VEDialogLayout textFieldWithWidth: 120.0];
  [field setFrameOrigin: NSMakePoint(10.0, 20.0)];
  [[window contentView] addSubview: field];
  for (NSString *number in @[ @"12,75", @"12.75" ])
    {
      [window makeFirstResponder: nil];
      [field setStringValue: number];
      CGFloat right = [number sizeWithAttributes:
        @{ NSFontAttributeName: [field font] }].width;
      PASS_EQUAL(doubleClicked(field, 7.0), number,
                 "a double click before the separator takes all of %s",
                 [number UTF8String]);
      PASS_EQUAL(doubleClicked(field, right - 2.0), number,
                 "and one behind it too");
    }
  [window makeFirstResponder: nil];
  [field setStringValue: @"Beach.mov"];
  PASS_EQUAL(doubleClicked(field, 10.0), @"Beach",
             "in a text it takes the word");
  [window makeFirstResponder: nil];

  [window orderOut: nil];
  [VENumberText setDecimalSeparator: nil];
  [arp release];
  return 0;
}
