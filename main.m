/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import <GNUstepBase/NSString+GNUstepBase.h>
#import <signal.h>

#import "AppDelegate.h"
#import "VEAgentMethods.h"
#import "VEAgentSupport.h"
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

  /* A backslash and a colon are letters of a name like any other; the
   * toolkit would take "a\b.mov" for a file in a folder "a". */
  GSPathHandling("unix");

  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  /* videoedit-mcp asks for its tools this way when no VideoEdit runs; it
   * needs no display. */
  if (argc == 2 && strcmp(argv[1], "--agent-tools") == 0)
    {
      printf("%s\n",
             [VEAgentJSONString([VEAgentMethods toolTable]) UTF8String]);
      [pool drain];
      return 0;
    }
  /* The released GNUstep (base 1.31.1) can stop for good at the start: a
   * worker thread that is first to use a file handle sets up the classes
   * behind it, which read the defaults, while the main thread writes the
   * defaults and tells one of those classes. Each waits for the other. So
   * the classes are set up here, before there is a second thread. */
  [NSFileHandle fileHandleWithNullDevice];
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
