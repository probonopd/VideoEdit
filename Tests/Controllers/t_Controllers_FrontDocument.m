/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Menu actions work on the project in front. With the Mixer, Subtitles or
 * Preferences window in front, the document controller has no current
 * document, and Window > Mixer showed "No project is open" while one was.
 * The project in front is the frontmost project window, whatever other
 * windows lie above it. Needs DISPLAY: the windows are real. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "AppDelegate.h"
#import "VideoDocument.h"
#import "VERecoveryStore.h"
#include <unistd.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-front-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];
  [document showWindows];

  AppDelegate *delegate = [[AppDelegate alloc] init];

  NSWindow *utility =
    [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                styleMask: NSTitledWindowMask
                                  backing: NSBackingStoreBuffered
                                    defer: NO];
  [utility setTitle: @"Mixer"];
  [utility makeKeyAndOrderFront: nil];
  [utility makeMainWindow];
  PASS([NSApp mainWindow] != [[[document windowControllers] firstObject] window],
       "another window is in front of the project");
  PASS([delegate currentVideoDocument] == document,
       "the project in front is still the one menu actions work on");

  [utility orderOut: nil];
  [utility release];
  [delegate release];
  [document close];
  [arp release];
  return 0;
}
