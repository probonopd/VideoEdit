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

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEProject *project = [[VEProject alloc] init];
  ExportPanel *panel = [ExportPanel sharedPanel];
  panel.project = project;
  panel.suggestedName = @"Holiday";
  [panel showExportPanel];
  NSWindow *window = WindowTitled(@"Export Movie");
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
