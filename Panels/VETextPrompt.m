/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETextPrompt.h"
#import "VEDialogLayout.h"
#import "AppearanceMetrics.h"

@implementation VETextPrompt

+ (NSString *)runWithTitle:(NSString *)title
                     label:(NSString *)label
                      text:(NSString *)text
                   toolTip:(NSString *)toolTip
                    button:(NSString *)button
{
  NSWindow *panel =
    [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0,
                                                     METRICS_ALERT_MIN_WIDTH, 100)
                               styleMask: NSTitledWindowMask
                                 backing: NSBackingStoreBuffered
                                   defer: NO];
  [panel setTitle: title];
  /* A window releases itself when closed; this one is owned here. */
  [panel setReleasedWhenClosed: NO];

  NSView *content = [panel contentView];
  CGFloat labelWidth = [VEDialogLayout widthOfLabels: @[ label ]];
  VEDialogLayout *layout =
    [[VEDialogLayout alloc] initWithView: content
                                    left: METRICS_CONTENT_SIDE_MARGIN
                              labelWidth: labelWidth];

  CGFloat fieldWidth = METRICS_ALERT_MIN_WIDTH - 2 * METRICS_CONTENT_SIDE_MARGIN
                       - labelWidth - METRICS_SPACE_8;
  NSTextField *field = [VEDialogLayout textFieldWithWidth: fieldWidth];
  [field setStringValue: text ?: @""];
  [field setToolTip: toolTip];
  [layout addRowWithLabel: label controls: @[ field ]];

  NSButton *ok = [VEDialogLayout pushButtonWithTitle: button
                                              target: NSApp
                                              action: @selector(stopModal)];
  [ok setKeyEquivalent: @"\r"];
  NSButton *cancel =
    [VEDialogLayout pushButtonWithTitle: _(@"Cancel")
                                 target: NSApp
                                 action: @selector(abortModal)];
  [cancel setKeyEquivalent: @"\e"];
  [layout finishInWindow: panel buttons: @[ ok, cancel ]];
  [layout release];

  [panel makeFirstResponder: field];
  NSInteger result = [VEDialogLayout runModal: panel];
  NSString *typed = [[[field stringValue] copy] autorelease];
  [panel close];
  [panel release];

  return result == NSRunStoppedResponse ? typed : nil;
}

@end
