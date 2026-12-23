/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Escape leaves a panel, also while a field is being typed in, and what was
 * typed is kept, as with the Close button. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "VECommandStack.h"
#import "VEMediaAsset.h"
#import "VEPreferences.h"
#import "VEPreferencesPanel.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VERelinkDialog.h"
#import "VESubtitle.h"
#import "VESubtitlePanel.h"
#include <unistd.h>

@interface VESubtitlePanel (Tested)
- (void)close:(id)sender;
@end

static void pressEscape(NSWindow *window)
{
  [NSApp sendEvent: [NSEvent keyEventWithType: NSKeyDown
                                     location: NSZeroPoint
                                modifierFlags: 0
                                    timestamp: 0
                                 windowNumber: [window windowNumber]
                                      context: nil
                                   characters: @"\033"
                  charactersIgnoringModifiers: @"\033"
                                    isARepeat: NO
                                      keyCode: 9]];
}

static void typeInto(NSWindow *window, NSTextField *field, NSString *text)
{
  [window makeKeyAndOrderFront: nil];
  [window makeFirstResponder: field];
  [field selectText: nil];
  [[field currentEditor] insertText: text];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  [NSApp finishLaunching];

  NSString *records = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-escape-%d", (int)getpid()]];
  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store =
    [[VERecoveryStore alloc] initWithDirectory: records];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];

  VESubtitlePanel *subtitles = [VESubtitlePanel sharedPanel];
  [subtitles showForDocument: document];
  [subtitles addSubtitleAtTime: 1.0];
  typeInto([subtitles window], [subtitles valueForKey: @"textField"],
           @"Good morning");
  pressEscape([subtitles window]);
  PASS(![[subtitles window] isVisible],
       "Escape closes Subtitles while a field is typed in");
  PASS_EQUAL([[document.project.subtitles firstObject] text],
             @"Good morning", "and the words are kept");

  [subtitles showForDocument: document];
  typeInto([subtitles window], [subtitles valueForKey: @"textField"],
           @"Good night");
  [subtitles close: nil];
  PASS_EQUAL([[document.project.subtitles firstObject] text],
             @"Good night", "as they are with the Close button");
  [document.commandStack undo];
  PASS_EQUAL([[document.project.subtitles firstObject] text],
             @"Good morning", "in one step each");
  [subtitles showForDocument: document];
  typeInto([subtitles window], [subtitles valueForKey: @"textField"],
           @"Good morning");
  [subtitles close: nil];
  PASS([document.commandStack canRedo],
       "and the same words are no change, which would end Redo");

  VEPreferencesPanel *preferences = [VEPreferencesPanel sharedPanel];
  [preferences show];
  NSTextField *fps = [preferences valueForKey: @"fpsField"];
  double old = [VEPreferences sharedPreferences].defaultFPS;
  typeInto([preferences window], fps, @"24");
  pressEscape([preferences window]);
  PASS(![[preferences window] isVisible], "Escape closes Preferences as well");
  PASS([VEPreferences sharedPreferences].defaultFPS == 24.0,
       "and keeps the number");
  [VEPreferences sharedPreferences].defaultFPS = old;

  /* A popup keeps the keyboard focus after something was chosen in it. */
  [preferences show];
  NSPopUpButton *popup = [[[NSPopUpButton alloc]
    initWithFrame: NSMakeRect(0, 0, 120, 24) pullsDown: NO] autorelease];
  [popup addItemsWithTitles: @[ @"Window", @"Area" ]];
  [[[preferences window] contentView] addSubview: popup];
  [[preferences window] makeFirstResponder: popup];
  PASS([[preferences window] firstResponder] == popup, "a popup has the focus");
  [[popup cell] attachPopUpWithFrame: [popup bounds] inView: popup];
  pressEscape([preferences window]);
  PASS([[preferences window] isVisible]
       && ![[[[popup menu] menuRepresentation] window] isVisible],
       "Escape closes its open menu first");
  pressEscape([preferences window]);
  PASS(![[preferences window] isVisible], "and then the panel");
  [popup removeFromSuperview];

  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: @"/gone/beach.mp4"];
  VERelinkDialog *missing =
    [[VERelinkDialog alloc] initWithAssets: @[ asset ]];
  [missing makeKeyAndOrderFront: nil];
  pressEscape(missing);
  PASS(![missing isVisible], "and Locate Missing Media");
  PASS([[missing results] count] == 0, "where nothing is decided by it");
  [missing release];

  [document close];
  [document release];
  [[NSFileManager defaultManager] removeItemAtPath: records error: NULL];
  [arp release];
  return 0;
}
