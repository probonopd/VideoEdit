/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Projects that were opened or saved are offered again under File > Open
 * Recent, so a film can be continued without hunting for its file. The
 * list survives the session in the defaults, and it can be emptied. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "AppDelegate.h"
#import "VEDocumentController.h"
#import "VideoDocument.h"
#import "VERecentProjectsController.h"
#import "VERecoveryStore.h"
#import "VEProject.h"
#include <unistd.h>

@interface AppDelegate (Testing)
- (void)buildMenu;
@end

static NSURL *WrittenProject(NSString *name)
{
  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-recent-%d-%@.veproject", (int)getpid(),
              name]];
  NSURL *url = [NSURL fileURLWithPath: path];
  VEProject *project = [[VEProject alloc] init];
  [project writeToURL: url error: NULL];
  [project release];
  return url;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  NSDocumentController *dc = [VEDocumentController sharedDocumentController];
  [NSApplication sharedApplication];
  AppDelegate *delegate = [[AppDelegate alloc] init];
  [delegate buildMenu];

  VERecentProjectsController *recents =
    [VERecentProjectsController sharedController];
  [recents clearRecentProjects];

  NSMenu *fileMenu = [[[NSApp mainMenu] itemWithTitle: @"File"] submenu];
  NSMenuItem *recentItem =
    (NSMenuItem *)[fileMenu itemWithTitle: @"Open Recent"];
  PASS(recentItem != nil && [recentItem submenu] != nil,
       "the File menu offers the recently opened projects");
  NSMenu *recentMenu = [recentItem submenu];
  PASS([recentMenu numberOfItems] > 0
       && [[recentMenu itemAtIndex: 0] isEnabled] == NO,
       "an empty list says so instead of being empty");

  /* Opening a project remembers it. */
  NSURL *url = WrittenProject(@"one");
  NSError *error = nil;
  VideoDocument *document =
    (VideoDocument *)[dc openDocumentWithContentsOfURL: url
                                              display: NO
                                                error: &error];
  PASS(document != nil, "a project opens (%s)",
       error ? error.localizedDescription.UTF8String : "-");
  PASS([[recents recentProjectURLs] containsObject: url],
       "and is remembered as a recent project");

  NSMenuItem *entry = nil;
  for (NSMenuItem *item in [recentMenu itemArray])
    {
      if ([[item representedObject] isEqual: url])
        entry = item;
    }
  PASS(entry != nil, "the menu has an entry for it");
  PASS([entry action] != NULL && [entry target] != nil,
       "which does something when it is chosen");

  /* Choosing it opens that project rather than a second copy of it. */
  NSUInteger before = [[dc documents] count];
  [[entry target] performSelector: [entry action] withObject: entry];
  PASS([[dc documents] count] == before,
       "choosing an already open project brings up the same one");

  [document close];

  /* Emptying the list empties the menu with it. */
  [recents clearRecentProjects];
  PASS([[recents recentProjectURLs] count] == 0,
       "the list of recent projects can be emptied");
  PASS([[recentMenu itemAtIndex: 0] isEnabled] == NO,
       "and the menu says there is nothing to offer");

  [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
  [delegate release];
  [arp release];
  return 0;
}
