/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import <signal.h>

#import "AppDelegate.h"
#import "VEApplication.h"
#import "VEDocumentController.h"

// Manual NSApplication setup instead of NSApplicationMain so the delegate
// is wired programmatically and no .gorm principal object is needed.
int main(int argc, char **argv)
{
  struct sigaction sa;
  memset(&sa, 0, sizeof(sa));
  sa.sa_handler = SIG_IGN;
  sa.sa_flags = SA_RESTART;
  sigemptyset(&sa.sa_mask);
  sigaction(SIGPIPE, &sa, NULL);

  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  AppDelegate *delegate = [[AppDelegate alloc] init];

  /* The first document controller created becomes the shared one, and
   * NSApplication asks for it while launching. */
  [VEDocumentController sharedDocumentController];
  [VEApplication sharedApplication];
  [NSApp setDelegate: delegate];

  // Never returns while the app is running; pool cleanup only matters on exit.
  [NSApp run];

  [delegate release];
  [pool drain];
  return 0;
}
