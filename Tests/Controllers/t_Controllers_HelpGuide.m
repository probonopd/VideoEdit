/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The help leads people who are new here by the names of menus, buttons and
 * labels. Each name is looked up in the running application, once in
 * English and once in German: a language is chosen when a program starts,
 * so the test runs itself for each. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "AppDelegate.h"
#import "ExportPanel.h"
#import "InspectorController.h"
#import "MainWindowController.h"
#import "TitlePanel.h"
#import "TransitionPicker.h"
#import "VECaptureOverlay.h"
#import "VECapturePanel.h"
#import "VEClip.h"
#import "VEHelpPanel.h"
#import "VEMediaAsset.h"
#import "VEConnectPanel.h"
#import "VEPreferencesPanel.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VESoundInput.h"
#import "VETestFixtures.h"
#import "VETimeline.h"
#import "VideoDocument.h"
#import "ViewerController.h"

#include <objc/runtime.h>
#include <unistd.h>

@interface AppDelegate (UnderTest)
- (void)buildMenu;
@end

static void collectPaths(NSMenu *menu, NSArray *path, NSMutableSet *into)
{
  for (NSMenuItem *item in [menu itemArray])
    {
      NSArray *here = [path arrayByAddingObject: [item title]];
      [into addObject: here];
      if ([item submenu] != nil)
        collectPaths([item submenu], here, into);
    }
}

/* What can be read on the buttons, popups and labels of a view. */
static void collectNames(NSView *view, NSMutableSet *into)
{
  if ([view isKindOfClass: [NSPopUpButton class]])
    [into addObjectsFromArray: [(NSPopUpButton *)view itemTitles]];
  else if ([view isKindOfClass: [NSButton class]])
    [into addObject: [(NSButton *)view title]];
  else if ([view isKindOfClass: [NSTextField class]])
    [into addObject: [(NSTextField *)view stringValue]];
  if ([view isKindOfClass: [NSTabView class]])
    for (NSTabViewItem *item in [(NSTabView *)view tabViewItems])
      {
        [into addObject: [item label]];
        collectNames([item view], into);
      }
  for (NSView *sub in [view subviews])
    collectNames(sub, into);
}

static VEMediaAsset *addAsset(VideoDocument *document, NSString *path,
                              VEMediaType type)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.name = [path lastPathComponent];
  asset.mediaType = type;
  asset.hasAudio = type == VEMediaTypeAudio;
  asset.durationSeconds = 2.0;
  [document.project addAsset: asset];
  return asset;
}

static VEClip *addClip(VideoDocument *document, VEMediaAsset *asset,
                       VETrackKind kind)
{
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = 2.0;
  [[document.project.timeline trackForKind: kind] addClip: clip];
  return clip;
}

/* No microphone of this machine is opened for the names in a window. */
static id NoMicrophones(id self, SEL _cmd)
{
  return @[];
}

/* The windows for recording: the voice-over takes the place of the other. */
static void collectRecording(VideoDocument *document, NSMutableSet *into)
{
  VECapturePanel *panel = [VECapturePanel sharedPanel];
  [panel showForDocument: document];
  collectNames([[panel window] contentView], into);
  [panel showVoiceOverForDocument: document];
  collectNames([[panel window] contentView], into);
  /* What the button is called while it records. */
  [into addObject: _(@"Stop Recording")];
  [[panel window] performClose: nil];

  VECaptureControl *control = [[VECaptureControl alloc]
    initWithTarget: nil pauseAction: NULL stopAction: NULL];
  PASS([control showBeside: NSMakeRect(0, 0, 320, 180)],
       "there is room for Pause and Stop beside a small area");
  collectNames([[control window] contentView], into);
  [control hide];
  [control release];
}

static void testGuide(BOOL german)
{
  AppDelegate *delegate = [[AppDelegate alloc] init];
  [delegate buildMenu];
  NSMutableSet *paths = [NSMutableSet set];
  collectPaths([NSApp mainMenu], @[], paths);
  /* Where the menus stand below each other, GNUstep puts what is in the
   * application's menu into the main menu itself, which then carries the
   * application's name: "VideoEdit > Preferences..." reads the same. */
  NSString *application = [[[NSApp mainMenu] itemAtIndex: 0] title];
  if (![application isEqualToString: @"VideoEdit"])
    for (NSMenuItem *item in [[NSApp mainMenu] itemArray])
      if ([item submenu] == nil)
        [paths addObject: @[ @"VideoEdit", [item title] ]];

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-help-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];
  VEMediaAsset *film = addAsset(document, VETestRampMP4(), VEMediaTypeVideo);
  VEMediaAsset *photo = addAsset(document, VETestPNG(), VEMediaTypeImage);
  VEMediaAsset *music =
    addAsset(document, VETestLoudQuietWAV(), VEMediaTypeAudio);

  NSMutableSet *names = [NSMutableSet set];
  MainWindowController *controller = document.mainWindowController;
  for (NSToolbarItem *item in [[[controller window] toolbar] items])
    [names addObject: [item label]];
  [document.viewerController showAsset: film];
  collectNames([[controller window] contentView], names);
  InspectorController *inspector = document.inspectorController;
  for (VEClip *clip in @[ addClip(document, film, VETrackKindMain),
                          addClip(document, photo, VETrackKindMain),
                          addClip(document, photo, VETrackKindOverlay),
                          addClip(document, music, VETrackKindMusic) ])
    {
      [inspector showForClip: clip];
      collectNames([inspector panel], names);
    }

  TitlePanel *title = [TitlePanel sharedPanel];
  title.frameSize = NSMakeSize(1280, 720);
  [title showTitlePanel];
  [[TransitionPicker sharedPicker] setNumberOfCuts: 2];
  [[TransitionPicker sharedPicker] showTransitionPicker];
  ExportPanel *export = [ExportPanel sharedPanel];
  export.project = document.project;
  [export showExportPanel];
  [[VEPreferencesPanel sharedPanel] show];
  [[VEConnectPanel sharedPanel] show];
  collectRecording(document, names);
  for (NSWindow *window in [NSApp windows])
    if (window != [controller window])
      collectNames([window contentView], names);

  NSArray<VEHelpTopic *> *topics = [VEHelpPanel topics];
  NSUInteger looked = 0;
  for (VEHelpTopic *topic in topics)
    for (NSArray<NSString *> *path in topic.menuPaths)
      {
        looked++;
        BOOL there = [path count] > 1 ? [paths containsObject: path]
                                      : [names containsObject: path[0]];
        NSString *place = [path componentsJoinedByString: @" > "];
        NSString *read = [place stringByTrimmingCharactersInSet:
          [NSCharacterSet characterSetWithCharactersInString: @":"]];
        PASS(there && [topic.answer rangeOfString: read].length > 0,
             "\"%s\" leads to %s", [topic.question UTF8String],
             [place UTF8String]);
      }
  PASS([topics count] > 25 && looked > 60, "the help names %lu places",
       (unsigned long)looked);

  VEHelpTopic *first = topics[0];
  PASS_EQUAL(first.question,
             german ? @"Der erste Film in zehn Minuten"
                    : @"Your first film in ten minutes",
             "a first film comes first");
  PASS([[first.answer componentsSeparatedByString: @"\n"] count] == 10,
       "step by step");

  VEHelpTopic *software = topics[1];
  PASS_EQUAL(software.question,
             german ? @"Software auf dem Bildschirm zeigen"
                    : @"Show software on the screen",
             "then a film about software");
  PASS([[software.answer componentsSeparatedByString: @"\n"] count] == 10,
       "step by step, too");

  VEHelpTopic *assistant = [topics lastObject];
  PASS_EQUAL(assistant.question,
             german ? @"Arbeiten mit einem KI-Assistenten"
                    : @"Working with an AI assistant",
             "an AI assistant comes last");
  PASS([[assistant.answer componentsSeparatedByString: @"\n"] count] == 7,
       "step by step as well");

  for (VEHelpTopic *topic in topics)
    PASS([topic.answer rangeOfString: @"...."].length == 0
         && [topic.answer rangeOfString: @"\u2026."].length == 0,
         "\"%s\" does not end a sentence in four dots",
         [topic.question UTF8String]);

  /* --- the list at the left leads to each page --- */
  VEHelpPanel *help = [VEHelpPanel sharedPanel];
  [help showGuide];
  NSTableView *contents = [help valueForKey: @"contentsView"];
  PASS([contents numberOfRows] == (NSInteger)[topics count],
       "every question is in the list of contents");
  NSClipView *seen = [[help.textView enclosingScrollView] contentView];
  PASS([seen bounds].origin.y == 0.0, "the help opens at its beginning");
  NSInteger row = 12;
  [contents selectRowIndexes: [NSIndexSet indexSetWithIndex: row]
        byExtendingSelection: NO];
  NSUInteger place = [[help.textView string]
    rangeOfString: [topics[row].question stringByAppendingString: @"\n"]]
      .location;
  NSRect line = [[help.textView layoutManager]
    lineFragmentRectForGlyphAtIndex: place effectiveRange: NULL];
  CGFloat top = NSMinY(line) + [help.textView textContainerOrigin].y
                - [seen bounds].origin.y;
  PASS(top >= 0.0 && top < 24.0,
       "a click on a question brings it to the top (%g)", top);
  [help showGlossary];
  PASS([contents numberOfRows] > 40 && [contents selectedRow] < 1
       && [seen bounds].origin.y == 0.0,
       "the glossary has such a list, too, and opens at its beginning");
  [document close];
  [document release];
  [delegate release];
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  if (argc > 1)
    {
      method_setImplementation(
        class_getClassMethod([VESoundInput class], @selector(microphones)),
        (IMP)NoMicrophones);
      [NSApplication sharedApplication];
      testGuide(strstr(argv[2], "German") != NULL);
    }
  else
    for (NSString *language in @[ @"English", @"German" ])
      {
        NSTask *task = [NSTask launchedTaskWithLaunchPath:
            [[NSBundle mainBundle] executablePath]
          arguments: @[ @"-NSLanguages",
                        [NSString stringWithFormat: @"(%@)", language] ]];
        [task waitUntilExit];
        PASS([task terminationStatus] == 0, "the help was read in %s",
             [language UTF8String]);
      }
  [arp release];
  return 0;
}
