/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

#import "AppDelegate.h"

// Manual NSApplication setup instead of NSApplicationMain so the delegate
// is wired programmatically and no .gorm principal object is needed.
int main(int argc, char **argv)
{
  signal(SIGPIPE, SIG_IGN);
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  AppDelegate *delegate = [[AppDelegate alloc] init];

  [NSApplication sharedApplication];
  [NSApp setDelegate: delegate];

  // Never returns while the app is running; pool cleanup only matters on exit.
  [NSApp run];

  [delegate release];
  [pool drain];
  return 0;
}
