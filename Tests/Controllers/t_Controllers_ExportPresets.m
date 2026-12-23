/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The export window ignored the project: it always started at 1920x1080
 * and 30 fps, so a vertical or 25 fps film came out squeezed and with
 * doubled frames. It starts as the project is. It asked for formats,
 * codecs and bitrates; it now asks what the film is for, which brings a
 * size in the project's shape, its frame rate, and a format that plays
 * where the film is going. A film for mail fits into a mail. What is set
 * by hand is Custom and kept. Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "ExportPanel.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VEInputEvents.h"
#import "VEMediaAsset.h"
#include <unistd.h>

static void Choose(ExportPanel *panel, NSString *title)
{
  NSPopUpButton *popup = [panel valueForKey: @"presetPopup"];
  [popup selectItemWithTitle: title];
  if (![[popup titleOfSelectedItem] isEqualToString: title])
    [NSException raise: NSInvalidArgumentException
                format: @"There is no choice %@", title];
  [NSApp sendAction: [popup action] to: [popup target] from: popup];
}

static NSString *Size(ExportPanel *panel)
{
  return [NSString stringWithFormat: @"%@x%@@%@",
    [[panel valueForKey: @"widthField"] stringValue],
    [[panel valueForKey: @"heightField"] stringValue],
    [[panel valueForKey: @"fpsField"] stringValue]];
}

static NSInteger Kbps(ExportPanel *panel)
{
  return [[panel valueForKey: @"videoBitrateField"] integerValue];
}

static NSString *Popup(ExportPanel *panel, NSString *key)
{
  return [[panel valueForKey: key] titleOfSelectedItem];
}

static void SetLength(VEProject *project, double seconds)
{
  VEClip *clip = [project.timeline.mainTrack.clips firstObject];
  if (clip == nil)
    {
      clip = [VEClip clipWithAssetID: @"asset"];
      clip.sourceOut = seconds;
      [project.timeline appendClipsToMain: @[ clip ]];
      [clip release];
      return;
    }
  clip.sourceOut = seconds;
  [project.timeline packMainTrack];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEProject *project = [[VEProject alloc] init];
  project.settings.width = 1080;
  project.settings.height = 1920;
  project.settings.fps = 25;
  SetLength(project, 60.0);

  ExportPanel *panel = [ExportPanel sharedPanel];
  panel.project = project;
  panel.suggestedName = @"Story";
  [panel showExportPanel];
  NSTextField *path = [panel valueForKey: @"outputPathField"];

  PASS_EQUAL(Size(panel), @"1080x1920@25",
             "the export starts as the project is");
  PASS_EQUAL(Popup(panel, @"presetPopup"), @"Best Quality",
             "in its best quality");
  NSInteger best = Kbps(panel);

  /* A film made of a screen recording. */
  NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-purpose-%d", (int)getpid()]];
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath: folder withIntermediateDirectories: YES
                 attributes: nil error: NULL];
  NSString *recorded = [folder stringByAppendingPathComponent:
    @"Screen Recording 2026-01-31 12-34-56.mkv"];
  [@"VideoEdit-Events 1 640 400\n" writeToFile:
      [VEInputEvents pathForRecording: recorded] atomically: YES
                       encoding: NSUTF8StringEncoding error: NULL];
  VEMediaAsset *recording = [[VEMediaAsset new] autorelease];
  recording.fileURL = [NSURL fileURLWithPath: recorded];
  VEClip *onlyClip = [project.timeline.mainTrack.clips firstObject];
  NSString *formerAsset = [[onlyClip.assetID copy] autorelease];
  [project addAsset: recording];
  onlyClip.assetID = recording.uniqueID;
  [panel showExportPanel];
  PASS_EQUAL(Popup(panel, @"presetPopup"), @"Screen Recording",
             "a film of screen recordings is exported as one");
  Choose(panel, @"Web");
  [panel showExportPanel];
  PASS_EQUAL(Popup(panel, @"presetPopup"), @"Web",
             "but not against the user's choice");
  onlyClip.assetID = formerAsset;
  [fm removeItemAtPath: folder error: NULL];

  Choose(panel, @"Web");
  PASS_EQUAL(Size(panel), @"1080x1920@25",
             "Web keeps the project's shape and frame rate");
  PASS_EQUAL(Popup(panel, @"formatPopup"), @"MP4", "as MP4");
  PASS_EQUAL(Popup(panel, @"codecPopup"), @"H.264",
             "with H.264, which every browser plays");
  PASS(Kbps(panel) < best && Kbps(panel) > 4000,
       "at a bitrate suited to streaming (%ld)", (long)Kbps(panel));

  /* What it means is said in the terms of the industry. */
  [[panel valueForKey: @"videoBitrateField"] setStringValue: @"8000"];
  [panel performSelector: @selector(updateEstimate)];
  PASS_EQUAL([[panel valueForKey: @"summaryLabel"] stringValue],
             @"H.264, 1080 x 1920, 25 fps, 8 Mbit/s, AAC 192 kbit/s, 48 kHz",
             "the panel says what the purpose means");
  PASS_EQUAL([[panel valueForKey: @"gopLabel"] stringValue],
             @"50 frames (2 s)", "the GOP size is in frames");

  Choose(panel, @"Custom");
  PASS_EQUAL(Size(panel), @"1080x1920@25", "Custom changes nothing");

  Choose(panel, @"4K 2160p");
  PASS_EQUAL(Size(panel), @"2160x3840@25", "4K is 2160 lines");

  /* Small text of a recorded screen suffers when the film gets smaller. */
  {
    int width = project.settings.width, height = project.settings.height;
    NSTextField *estimate = [panel valueForKey: @"estimateLabel"];
    project.settings.width = 2560;
    project.settings.height = 1440;
    Choose(panel, @"Web");
    PASS([[estimate stringValue] hasSuffix: @"scaled down from 2560 x 1440"],
         "a film that gets smaller says so (%s)",
         [[estimate stringValue] UTF8String]);
    Choose(panel, @"Best Quality");
    PASS([[estimate stringValue] rangeOfString: @"scaled"].location
         == NSNotFound, "one that keeps its size does not");
    project.settings.width = width;
    project.settings.height = height;
  }
  project.settings.width = 2560;
  project.settings.height = 1440;
  Choose(panel, @"Screen Recording");
  PASS_EQUAL(Size(panel), @"2560x1440@25",
             "a recorded screen is not made smaller, which blurs its text");
  PASS([[[panel valueForKey: @"estimateLabel"] stringValue]
         rangeOfString: @"at most"].location != NSNotFound,
       "a screen that stands still needs less than is announced");
  project.settings.width = 1080;
  project.settings.height = 1920;

  /* Mail: 25 MB less what the mail adds. */
  for (NSNumber *seconds in @[ @20, @60, @300, @480 ])
    {
      SetLength(project, [seconds doubleValue]);
      Choose(panel, @"Small Enough to Mail");
      double megabytes = (Kbps(panel) + 128) * [seconds doubleValue] / 8000.0;
      PASS(megabytes <= 18.5, "%d s for mail are %.1f MB at %s", [seconds intValue],
           megabytes, [Size(panel) UTF8String]);
    }
  SetLength(project, 3 * 3600.0);
  Choose(panel, @"Small Enough to Mail");
  PASS([[[panel valueForKey: @"estimateLabel"] stringValue]
         rangeOfString: @"too long"].location != NSNotFound,
       "and three hours are too long for it, which it says");
  SetLength(project, 60.0);

  Choose(panel, @"Audio Only");
  PASS_EQUAL([[path stringValue] lastPathComponent], @"Story.m4a",
             "sound only is an M4A file");
  Choose(panel, @"Still Image");
  PASS_EQUAL([[path stringValue] lastPathComponent], @"Story.png",
             "one picture is a PNG file");
  PASS(![[panel valueForKey: @"settingsButton"] isEnabled],
       "for which there is nothing to set");
  Choose(panel, @"Vertical Video 9:16");
  PASS_EQUAL([[path stringValue] lastPathComponent], @"Story.mp4",
             "a film is a film file again");

  /* Another document, landscape at 30 fps. */
  VEProject *other = [[VEProject alloc] init];
  other.settings.width = 1280;
  other.settings.height = 720;
  other.settings.fps = 30;
  panel.project = other;
  [panel showExportPanel];
  PASS_EQUAL(Size(panel), @"1080x1920@30",
             "a phone held upright gets an upright film of any project");
  Choose(panel, @"Web");
  PASS_EQUAL(Size(panel), @"1280x720@30",
             "Web does not blow up a small project");

  /* What does not fit together cannot be chosen together. */
  NSPopUpButton *format = [panel valueForKey: @"formatPopup"];
  NSPopUpButton *codec = [panel valueForKey: @"codecPopup"];
  [format selectItemAtIndex: 1];
  [NSApp sendAction: [format action] to: [format target] from: format];
  PASS_EQUAL([codec titleOfSelectedItem], @"VP9", "WebM brings its own codec");
  PASS_EQUAL(Popup(panel, @"presetPopup"), @"Custom", "and is Custom");
  [codec selectItemAtIndex: 0];
  [NSApp sendAction: [codec action] to: [codec target] from: codec];
  PASS_EQUAL([format titleOfSelectedItem], @"MP4",
             "H.264 takes a WebM back to MP4");

  /* Typing a size of one's own is Custom, and kept. */
  Choose(panel, @"Web");
  NSTextField *width = [panel valueForKey: @"widthField"];
  [width setStringValue: @"1000"];
  [[NSNotificationCenter defaultCenter]
    postNotificationName: NSControlTextDidChangeNotification object: width];
  PASS_EQUAL(Popup(panel, @"presetPopup"), @"Custom",
             "a size typed in makes it Custom");
  [panel showExportPanel];
  PASS_EQUAL(Size(panel), @"1000x720@30",
             "and stays when the window opens again");

  [project release];
  [other release];
  [arp release];
  return 0;
}
