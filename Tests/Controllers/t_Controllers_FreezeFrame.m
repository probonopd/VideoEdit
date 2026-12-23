/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Timeline > Add Freeze Frame holds the picture at the playhead for two
 * seconds: the clip under the playhead in the main storyline is split
 * there, the still goes in between and what follows moves later. One
 * step to undo. Needs DISPLAY: the document has real windows. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "AppDelegate.h"
#import "VideoDocument.h"
#import "TimelineController.h"
#import "VETimelineView.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VERecoveryStore.h"
#import "MainWindowController.h"
#include <unistd.h>

@interface AppDelegate (Testing)
- (void)buildMenu;
@end

static NSMenuItem *findItem(NSMenu *menu, NSString *title)
{
  for (NSMenuItem *item in [menu itemArray])
    {
      if ([[item title] isEqualToString: title])
        return item;
      if ([item submenu] != nil)
        {
          NSMenuItem *found = findItem([item submenu], title);
          if (found != nil)
            return found;
        }
    }
  return nil;
}

static NSString *Describe(VETimeline *timeline)
{
  NSMutableArray *parts = [NSMutableArray array];
  for (VEClip *clip in timeline.mainTrack.clips)
    [parts addObject: [NSString stringWithFormat: @"%@%g-%g@%g",
      [clip isFrozen] ? @"still " : @"", clip.timelineStart,
      clip.timelineEnd, clip.sourceIn]];
  return [parts componentsJoinedByString: @", "];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  NSString *storeDir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-freeze-%d", (int)getpid()]];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory: storeDir];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];

  TimelineController *controller = document.timelineController;
  VETimeline *timeline = document.project.timeline;
  MainWindowController *window = document.mainWindowController;

  for (int i = 0; i < 2; i++)
    {
      VEClip *clip = [VEClip clipWithAssetID: @"asset"];
      clip.sourceIn = 0.0;
      clip.sourceOut = 4.0;
      [timeline appendClipsToMain: @[ clip ]];
      [clip release];
    }
  [[controller timelineView] reloadData];

  AppDelegate *delegate = [AppDelegate new];
  [delegate buildMenu];
  NSMenuItem *item = findItem([NSApp mainMenu], @"Add Freeze Frame");
  PASS(item != nil && [window respondsToSelector: [item action]],
       "Timeline has Add Freeze Frame");

  [controller setPlayheadTime: 1.0];
  PASS([window validateMenuItem: item], "which works over a clip");
  [window performSelector: [item action] withObject: item];
  PASS_EQUAL(Describe(timeline),
             @"0-1@0, still 1-3@1, 3-6@1, 6-10@0",
             "the clip is split at the playhead, the still holds its frame"
             " for two seconds and the rest moves later");

  [document.commandStack undo];
  PASS_EQUAL(Describe(timeline), @"0-4@0, 4-8@0", "one undo takes it back");

  [controller setPlayheadTime: 4.0];
  [window performSelector: [item action] withObject: item];
  PASS_EQUAL(Describe(timeline), @"0-4@0, still 4-6@0, 6-10@0",
             "at a cut the still goes in before the next clip");
  [document.commandStack undo];

  [controller setPlayheadTime: 3.95];
  [window performSelector: [item action] withObject: item];
  PASS_EQUAL(Describe(timeline), @"0-4@0, still 4-6@3.95, 6-10@0",
             "close to a cut it goes to the cut and nothing is split");
  [document.commandStack undo];
  PASS_EQUAL(Describe(timeline), @"0-4@0, 4-8@0", "undone in one step");

  [controller setPlayheadTime: 9.0];
  PASS(![window validateMenuItem: item], "past the film there is nothing to freeze");

  [delegate release];
  [document close];
  [document release];
  [[NSFileManager defaultManager] removeItemAtPath: storeDir error: NULL];
  [arp release];
  return 0;
}
