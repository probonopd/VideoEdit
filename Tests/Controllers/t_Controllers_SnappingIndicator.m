/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Users could not tell whether snapping was on: the Snap toolbar icon and
 * the Toggle Snapping menu item must show the timeline's real state after
 * every way of toggling it. Needs DISPLAY: toolbar items build buttons. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MainWindowController.h"
#import "VETimelineView.h"

@interface MainWindowController (SnappingTestAccess)
- (NSImage *)toolbarIconNamed:(NSString *)name;
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
     itemForItemIdentifier:(NSString *)itemIdentifier
 willBeInsertedIntoToolbar:(BOOL)willInsert;
@end

static NSEvent *KeyEvent(NSString *chars)
{
  return [NSEvent keyEventWithType: NSKeyDown
                          location: NSZeroPoint
                     modifierFlags: 0
                         timestamp: 0
                      windowNumber: 0
                           context: nil
                        characters: chars
       charactersIgnoringModifiers: chars
                         isARepeat: NO
                           keyCode: 0];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  MainWindowController *controller = [[MainWindowController alloc] init];
  VETimelineView *timeline = controller.timelineView;
  NSToolbarItem *snapItem = [controller toolbar: nil
                          itemForItemIdentifier: @"Snap"
                      willBeInsertedIntoToolbar: YES];
  NSImage *onIcon = [controller toolbarIconNamed: @"snap"];
  NSImage *offIcon = [controller toolbarIconNamed: @"snap-off"];
  NSMenuItem *menuItem =
    [[NSMenuItem alloc] initWithTitle: @"Toggle Snapping"
                               action: @selector(toggleSnapping:)
                        keyEquivalent: @""];

  PASS(onIcon != offIcon, "on and off icons are distinct images");

  /* --- initial state --- */
  {
    PASS([timeline isSnappingEnabled], "snapping starts enabled");
    PASS(snapItem.image == onIcon, "Snap item shows the on icon");
    PASS([controller validateMenuItem: menuItem],
         "Toggle Snapping is enabled");
    PASS([menuItem state] == NSOnState, "Toggle Snapping is checked");
  }

  /* --- menu / toolbar action --- */
  {
    NSString *onTip = [[snapItem.toolTip copy] autorelease];
    [controller toggleSnapping: nil];
    PASS(![timeline isSnappingEnabled], "toggleSnapping: turns snapping off");
    PASS(snapItem.image == offIcon, "Snap item shows the off icon");
    PASS(![snapItem.toolTip isEqual: onTip], "Snap tooltip names the state");
    [controller validateMenuItem: menuItem];
    PASS([menuItem state] == NSOffState, "Toggle Snapping is unchecked");
  }

  /* --- bare T key inside the timeline --- */
  {
    [timeline keyDown: KeyEvent(@"t")];
    PASS([timeline isSnappingEnabled], "T turns snapping back on");
    PASS(snapItem.image == onIcon, "Snap item follows the T key");
    [controller validateMenuItem: menuItem];
    PASS([menuItem state] == NSOnState, "checkmark follows the T key");
  }

  /* --- items built later start in the current state --- */
  {
    timeline.snappingEnabled = NO;
    PASS(snapItem.image == offIcon, "Snap item follows the setter");
    NSToolbarItem *paletteItem = [controller toolbar: nil
                                itemForItemIdentifier: @"Snap"
                            willBeInsertedIntoToolbar: NO];
    PASS(paletteItem.image == offIcon, "new Snap item shows the off icon");
  }

  /* The controller is deliberately leaked: releasing it crashes in
   * VEMediaBrowserView's dealloc, which is unrelated to snapping. */
  [menuItem release];
  [arp release];
  return 0;
}
