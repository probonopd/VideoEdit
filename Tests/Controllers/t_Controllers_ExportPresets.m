/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The export window ignored the project: it always started at 1920x1080
 * and 30 fps, so a vertical or 25 fps film came out squeezed and with
 * doubled frames, and "Custom" (fifth in the popup) applied a phone preset
 * that was not even listed. The window starts as the project is; a size
 * preset keeps the project's shape and frame rate and brings the format,
 * codec and bitrates that suit it; Custom changes nothing. Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "ExportPanel.h"
#import "VEProject.h"
#import "VEProjectSettings.h"

static void Choose(ExportPanel *panel, NSString *title)
{
  NSPopUpButton *popup = [panel valueForKey: @"presetPopup"];
  [popup selectItemWithTitle: title];
  [NSApp sendAction: [popup action] to: [popup target] from: popup];
}

static NSString *Size(ExportPanel *panel)
{
  return [NSString stringWithFormat: @"%@x%@@%@",
    [[panel valueForKey: @"widthField"] stringValue],
    [[panel valueForKey: @"heightField"] stringValue],
    [[panel valueForKey: @"fpsField"] stringValue]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEProject *project = [[VEProject alloc] init];
  project.settings.width = 1080;
  project.settings.height = 1920;
  project.settings.fps = 25;

  ExportPanel *panel = [ExportPanel sharedPanel];
  panel.project = project;
  panel.suggestedName = @"Story";
  [panel showExportPanel];

  PASS_EQUAL(Size(panel), @"1080x1920@25",
             "the export starts as the project is");
  PASS_EQUAL([[panel valueForKey: @"presetPopup"] titleOfSelectedItem],
             @"Same as Project", "which the preset says");

  Choose(panel, @"Web");
  PASS_EQUAL(Size(panel), @"720x1280@25",
             "Web keeps the project's shape and frame rate at 720 lines");
  PASS_EQUAL([[panel valueForKey: @"formatPopup"] titleOfSelectedItem],
             @"MP4", "as MP4");
  PASS_EQUAL([[panel valueForKey: @"codecPopup"] titleOfSelectedItem],
             @"H.264", "with H.264, which every browser plays");
  PASS([[panel valueForKey: @"videoBitrateSlider"] doubleValue] == 5000,
       "at a bitrate suited to streaming");
  PASS_EQUAL([[panel valueForKey: @"videoBitrateLabel"] stringValue],
             @"5000 kbps", "which the label shows");
  PASS_EQUAL([[panel valueForKey: @"audioBitratePopup"] titleOfSelectedItem],
             @"128 kbps", "and a small audio bitrate");

  Choose(panel, @"Custom");
  PASS_EQUAL(Size(panel), @"720x1280@25", "Custom changes nothing");

  Choose(panel, @"4K 2160p");
  PASS_EQUAL(Size(panel), @"2160x3840@25", "4K is 2160 lines");

  /* Another document, landscape at 30 fps. */
  VEProject *other = [[VEProject alloc] init];
  other.settings.width = 1280;
  other.settings.height = 720;
  other.settings.fps = 30;
  panel.project = other;
  [panel showExportPanel];
  PASS_EQUAL(Size(panel), @"3840x2160@30",
             "the chosen preset follows the project it exports");

  /* Typing a size of one's own is Custom, and kept. */
  NSTextField *width = [panel valueForKey: @"widthField"];
  [width setStringValue: @"1000"];
  [[NSNotificationCenter defaultCenter]
    postNotificationName: NSControlTextDidChangeNotification object: width];
  PASS_EQUAL([[panel valueForKey: @"presetPopup"] titleOfSelectedItem],
             @"Custom", "a size typed in makes the preset Custom");
  [panel showExportPanel];
  PASS_EQUAL(Size(panel), @"1000x2160@30",
             "and stays when the window opens again");

  [project release];
  [other release];
  [arp release];
  return 0;
}
