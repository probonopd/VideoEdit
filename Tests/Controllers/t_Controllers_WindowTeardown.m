/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Releasing a window controller left its interface pointing at freed memory.
 * The window is not released before the pool that last saw it drains, and X
 * goes on delivering resize events to it, so the split view still asked the
 * freed controller how to lay the panes out and the controller read its
 * already released viewer. The toolbar made it worse: left on the window, its
 * teardown ran from inside -[NSWindow dealloc] and handed the
 * half-deallocated window to the shared validation center, which put it into
 * an autoreleased array that released it once more.
 * Needs DISPLAY: the window, its toolbar and its split views are real. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MainWindowController.h"

#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

/* A plain run dies of SIGSEGV instead of failing a test, so the tool asks
 * the runtime for zombies, which turn a message to a freed object into a
 * line on stderr. NSZombieEnabled is read in +initialize, which library
 * constructors trigger before main, so the tool re-executes itself with the
 * variable set rather than setting it here. */
static void
EnsureZombies(char **argv)
{
  if (getenv("NSZombieEnabled") != NULL)
    return;
  setenv("NSZombieEnabled", "YES", 1);
  execv(argv[0], argv);
  perror("execv");
  exit(1);
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *arp;
  MainWindowController *controller;
  NSWindow *window;
  NSString *logPath;
  NSString *log;
  int savedStderr, logFd;

  (void)argc;
  EnsureZombies(argv);

  arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  controller = [[MainWindowController alloc] init];
  [controller showWindow: nil];
  window = [controller window];

  PASS(window != nil, "the controller shows a real window");
  PASS([window toolbar] != nil, "the shown window carries the toolbar");

  /* Held the way the drained-later pool and the event queue hold it, so that
   * the window is still there to be resized after the controller is gone -
   * which is what happens for real and only sometimes, depending on when the
   * next resize event arrives. */
  [window retain];

  /* Zombie complaints are written to the stderr descriptor directly, so they
   * are collected from the file rather than from a log handler. */
  logPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_Controllers_WindowTeardown-%d.log",
                                (int)getpid()]];
  fflush(stderr);
  savedStderr = dup(2);
  logFd = open([logPath fileSystemRepresentation],
               O_RDWR | O_CREAT | O_TRUNC, 0600);
  PASS(savedStderr >= 0 && logFd >= 0, "stderr can be captured");
  dup2(logFd, 2);

  /* The window is deliberately not closed: the application releases its
   * window controllers at the end of a session too. The pool is drained
   * inside the captured section because that is where the second release of
   * the window used to land. */
  {
    NSAutoreleasePool *teardown = [NSAutoreleasePool new];

    [controller release];
    [teardown release];
  }

  /* Stands in for the resize events X keeps delivering: -setFrame:display:
   * makes the split views lay their panes out again, which is the path that
   * reached the freed controller and, through it, the freed viewer. The last
   * release of the window, and a drain of the pool the window's own teardown
   * autoreleases into, stay inside the captured section as well - that pool is
   * where the toolbar's parting shot at the dying window used to land. */
  {
    NSAutoreleasePool *resize = [NSAutoreleasePool new];

    [window setFrame: NSMakeRect(0, 0, 900, 600) display: NO];
    [window release];
    [resize release];
  }

  fflush(stderr);
  dup2(savedStderr, 2);
  close(savedStderr);
  close(logFd);

  log = [NSString stringWithContentsOfFile: logPath] ?: @"";
  [[NSFileManager defaultManager] removeFileAtPath: logPath handler: nil];

  PASS([log rangeOfString: @"deallocated instance"].location == NSNotFound,
       "resizing the window after its controller is gone reaches nothing freed");

  [arp release];
  return 0;
}
