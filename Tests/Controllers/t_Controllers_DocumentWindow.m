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

  /* Projects do not open exactly over each other. */
  NSRect screen = [[window screen] visibleFrame];
  NSMutableArray *others = [NSMutableArray array];
  NSMutableSet *places = [NSMutableSet setWithObject:
    NSStringFromPoint([window frame].origin)];
  BOOL inside = YES;
  for (int i = 0; i < 9; i++)
    {
      MainWindowController *other =
        [[[MainWindowController alloc] init] autorelease];
      NSDocument *second = [[[NSDocument alloc] init] autorelease];
      [second addWindowController: other];
      [other showWindow: nil];
      [others addObject: second];
      [places addObject: NSStringFromPoint([[other window] frame].origin)];
      inside = inside && NSContainsRect(screen, [[other window] frame]);
      if (i == 0)
        PASS(NSMinX([[other window] frame]) - NSMinX([window frame]) >= 15.0
             && NSMaxY([window frame]) - NSMaxY([[other window] frame]) >= 15.0,
             "a second project opens down to the right of the first");
    }
  PASS([places count] == 10, "ten projects have ten places (%lu)",
       (unsigned long)[places count]);
  PASS(inside || NSWidth(screen) < 1230 || NSHeight(screen) < 830,
       "all of them on the screen");
  [window setFrameOrigin: NSMakePoint(40, 40)];
  NSRect moved = [window frame];
  [controller showWindow: nil];
  PASS(NSEqualRects(moved, [window frame]),
       "a window that is shown again stays where the user put it");
  for (NSDocument *second in others)
    [second close];

  PASS_RUNS(([document close], [document release], [controller release]),
            "closing the document releases it and its window controller");
  [arp release];
  return 0;
}
