/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* AppDelegate forwards untargeted menu actions (Toggle Snapping, Undo,
 * Cut...) to the current document, which NSDocumentController finds
 * through the main window's controller - so MainWindowController has to
 * own its window. Needs DISPLAY: the window is real. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MainWindowController.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  MainWindowController *controller = [[MainWindowController alloc] init];
  NSDocument *document = [[NSDocument alloc] init];
  [document addWindowController: controller];
  [controller showWindow: nil];
  NSWindow *window = [controller window];
  NSDocumentController *dc = [NSDocumentController sharedDocumentController];

  PASS(window != nil, "controller exposes its main window");
  PASS([window windowController] == controller,
       "main window knows its controller");
  PASS([dc documentForWindow: window] == document,
       "document is found from its main window");
  PASS([window isReleasedWhenClosed],
       "the document learns when its main window is closed");

  PASS_RUNS(([document close], [document release], [controller release]),
            "closing the document releases it and its window controller");
  [arp release];
  return 0;
}
