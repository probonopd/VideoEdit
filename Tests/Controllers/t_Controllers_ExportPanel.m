/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The export window's labels sat on grey bands inside its tabs, and its
 * output path started empty, so every export began with Browse... The
 * labels must not paint a background of their own there, and the path
 * starts as the project's name in the Movies folder with the extension of
 * the chosen format, following the format when it changes. Needs DISPLAY:
 * the panel is a real window. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "ExportPanel.h"
#import "VEExportSettings.h"
#import "VEExportTask.h"
#import "VEProject.h"

static NSWindow *WindowTitled(NSString *title)
{
  for (NSWindow *window in [NSApp windows])
    if ([[window title] isEqualToString: title])
      return window;
  return nil;
}

/* Labels (fields that cannot be edited) that paint their own background,
 * anywhere below view. */
static NSUInteger OpaqueLabels(NSView *view)
{
  NSUInteger count = 0;
  if ([view isKindOfClass: [NSTextField class]]
      && ![(NSTextField *)view isEditable]
      && [(NSTextField *)view drawsBackground])
    count++;
  for (NSView *sub in [view subviews])
    count += OpaqueLabels(sub);
  return count;
}

static NSUInteger ControlsWithoutToolTip(NSView *view)
{
  NSUInteger count = 0;
  if ([view isKindOfClass: [NSTabView class]])
    {
      for (NSTabViewItem *item in [(NSTabView *)view tabViewItems])
        count += ControlsWithoutToolTip([item view]);
      return count;
    }
  if ([view isKindOfClass: [NSControl class]] && [(NSControl *)view target] != nil
      && [[view toolTip] length] == 0)
    count++;
  for (NSView *sub in [view subviews])
    count += ControlsWithoutToolTip(sub);
  return count;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEProject *project = [[VEProject alloc] init];
  ExportPanel *panel = [ExportPanel sharedPanel];
  panel.project = project;
  panel.suggestedName = @"Holiday";
  [panel showExportPanel];
  NSWindow *window = WindowTitled(@"Export Film");
  PASS(window != nil, "the export window opens");

  NSTabView *tabs = nil;
  for (NSView *sub in [[window contentView] subviews])
    if ([sub isKindOfClass: [NSTabView class]])
      tabs = (NSTabView *)sub;
  NSUInteger opaque = 0;
  for (NSTabViewItem *item in [tabs tabViewItems])
    opaque += OpaqueLabels([item view]);
  PASS(tabs != nil && opaque == 0,
       "no label in the tabs paints a band of its own (%lu do)",
       (unsigned long)opaque);

  NSTextField *path = [panel valueForKey: @"outputPathField"];
  NSString *movies = [NSSearchPathForDirectoriesInDomains(
    NSMoviesDirectory, NSUserDomainMask, YES) firstObject];
  PASS_EQUAL([path stringValue],
             [movies stringByAppendingPathComponent: @"Holiday.mp4"],
             "the output path starts as the project in the Movies folder");

  /* Somebody who does not know what a bitrate is sees what the film can be
   * for; the rest waits behind a button. */
  PASS([tabs isHidden], "the technical settings are closed");
  CGFloat closed = NSHeight([window frame]);
  NSButton *more = [panel valueForKey: @"settingsButton"];
  [NSApp sendAction: [more action] to: [more target] from: more];
  PASS(![tabs isHidden] && NSHeight([window frame]) > closed + 100,
       "a button opens them");
  [NSApp sendAction: [more action] to: [more target] from: more];
  /* On a scaled screen it became a little smaller each time. */
  PASS([tabs isHidden] && fabs(NSHeight([window frame]) - closed) < 1.0,
       "and closes them again");
  for (int i = 0; i < 20; i++)
    [NSApp sendAction: [more action] to: [more target] from: more];
  PASS([tabs isHidden] && fabs(NSHeight([window frame]) - closed) < 1.0,
       "at the same height however often (%.2f, %.2f)",
       NSHeight([window frame]), closed);
  NSUInteger silent = ControlsWithoutToolTip([window contentView]);
  PASS(silent == 0, "every control has a tooltip (%lu have none)",
       (unsigned long)silent);

  NSPopUpButton *hardware = [panel valueForKey: @"hardwarePopup"];
  PASS([[panel valueForKey: @"settings"] gpuType] == VEExportGpuTypeAuto
       && [hardware numberOfItems] == 2 + [VEExportTask vaapiAvailable]
            + [VEExportTask nvencAvailable],
       "the graphics card is used by itself, and only what is there is "
       "offered");
  [hardware selectItemWithTag: VEExportGpuTypeNone];
  PASS([[panel valueForKey: @"settings"] gpuType] == VEExportGpuTypeNone,
       "and can be left out");

  NSPopUpButton *format = [panel valueForKey: @"formatPopup"];
  [format selectItemAtIndex: 3];
  [NSApp sendAction: [format action] to: [format target] from: format];
  PASS_EQUAL([path stringValue],
             [movies stringByAppendingPathComponent: @"Holiday.mkv"],
             "and takes the extension of the chosen format");

  [path setStringValue: @"/tmp/elsewhere/cut.mkv"];
  [window orderOut: nil];
  [panel showExportPanel];
  PASS_EQUAL([path stringValue], @"/tmp/elsewhere/cut.mkv",
             "a path the user chose is kept when the window opens again");

  [window orderOut: nil];
  [project release];
  [arp release];
  return 0;
}
