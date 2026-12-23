/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Every core editing operation has a keyboard equivalent (SPEC 41): in
 * the timeline [ and ] cut a clip's start or end off at the playhead and
 * , and . nudge a clip on a track by a frame, each one undoable step;
 * and the operations that only had a toolbar button - adding a title or
 * a transition, playing, showing the inspector, going to the media -
 * are in the menus with a key. */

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
#import "ViewerController.h"
#include <unistd.h>

@interface AppDelegate (Testing)
- (void)buildMenu;
@end

static NSEvent *keyEvent(NSView *view, unichar key)
{
  NSString *characters = [NSString stringWithCharacters: &key length: 1];
  return [NSEvent keyEventWithType: NSKeyDown
                          location: NSZeroPoint
                     modifierFlags: 0
                         timestamp: 0
                      windowNumber: [[view window] windowNumber]
                           context: nil
                        characters: characters
       charactersIgnoringModifiers: characters
                         isARepeat: NO
                           keyCode: 0];
}

/* Buttons whose title is only a symbol, such as |< or K. */
static void collectSymbolButtons(NSView *view, NSMutableArray *found)
{
  /* One that is hidden and says nothing at all gets its words and its tool
   * tip when there is something to say. */
  if ([view isKindOfClass: [NSButton class]]
      && [[(NSButton *)view title] length] <= 2
      && !([view isHidden] && [[(NSButton *)view title] length] == 0
           && [(NSButton *)view image] == nil))
    [found addObject: view];
  for (NSView *sub in [view subviews])
    collectSymbolButtons(sub, found);
}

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

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  NSString *storeDir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-keys-%d", (int)getpid()]];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory: storeDir];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];

  TimelineController *controller = document.timelineController;
  VETimeline *timeline = document.project.timeline;
  VETimelineView *view = [controller timelineView];
  double frame = 1.0 / document.project.settings.fps;

  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.sourceIn = 0.0;
  clip.sourceOut = 6.0;
  [timeline appendClipsToMain: @[ clip ]];
  NSString *clipID = [[clip.uniqueID copy] autorelease];
  [clip release];
  [view reloadData];

  /* --- cutting off at the playhead --- */
  view.selectedClipIDs = @[ clipID ];
  [controller setPlayheadTime: 1.0];
  [view keyDown: keyEvent(view, '[')];
  VEClip *trimmed = [timeline clipWithID: clipID];
  PASS(fabs(trimmed.timelineDuration - 5.0) < 1e-6
       && fabs(trimmed.sourceIn - 1.0) < 1e-6,
       "[ cuts the start off at the playhead (%g s long, from %g)",
       trimmed.timelineDuration, trimmed.sourceIn);
  PASS([document isDocumentEdited], "which counts as a change");

  [controller setPlayheadTime: 3.0];
  [view keyDown: keyEvent(view, ']')];
  trimmed = [timeline clipWithID: clipID];
  PASS(fabs(trimmed.timelineEnd - 3.0) < 1e-6,
       "] cuts the end off at the playhead (ends at %g)",
       trimmed.timelineEnd);
  [document.commandStack undo];
  [document.commandStack undo];
  trimmed = [timeline clipWithID: clipID];
  PASS(fabs(trimmed.timelineDuration - 6.0) < 1e-6,
       "both come back with undo (%g s)", trimmed.timelineDuration);

  [controller setPlayheadTime: 10.0];
  [view keyDown: keyEvent(view, ']')];
  PASS([document.commandStack canRedo]
       && fabs([timeline clipWithID: clipID].timelineDuration - 6.0) < 1e-6,
       "with the playhead outside the clip nothing is cut");

  /* --- nudging on a track --- */
  VEClip *overlay = [VEClip clipWithAssetID: @"asset"];
  overlay.sourceIn = 0.0;
  overlay.sourceOut = 2.0;
  VETrack *overlayTrack = [timeline trackForKind: VETrackKindOverlay];
  if (overlayTrack == nil)
    {
      [controller addTrackOfKind: VETrackKindOverlay];
      overlayTrack = [timeline trackForKind: VETrackKindOverlay];
    }
  overlay.timelineStart = 2.0;
  [overlayTrack addClip: overlay];
  NSString *overlayID = [[overlay.uniqueID copy] autorelease];
  [overlay release];
  [view reloadData];

  view.selectedClipIDs = @[ overlayID ];
  [view keyDown: keyEvent(view, '.')];
  PASS(fabs([timeline clipWithID: overlayID].timelineStart - (2.0 + frame))
         < 1e-6,
       ". nudges a clip a frame later (%g)",
       [timeline clipWithID: overlayID].timelineStart);
  [view keyDown: keyEvent(view, ',')];
  [view keyDown: keyEvent(view, ',')];
  PASS(fabs([timeline clipWithID: overlayID].timelineStart - (2.0 - frame))
         < 1e-6,
       ", nudges it earlier (%g)",
       [timeline clipWithID: overlayID].timelineStart);
  [document.commandStack undo];
  PASS(fabs([timeline clipWithID: overlayID].timelineStart - 2.0) < 1e-6,
       "each nudge is its own step to undo");

  /* --- symbols say what they do --- */
  NSMutableArray *symbols = [NSMutableArray array];
  collectSymbolButtons([[document.mainWindowController window] contentView],
                       symbols);
  NSUInteger unexplained = 0;
  for (NSButton *button in symbols)
    if ([[button toolTip] length] == 0)
      {
        unexplained++;
        NSLog(@"no tool tip: %@", [button title]);
      }
  PASS([symbols count] >= 4 && unexplained == 0,
       "every button that shows only a symbol has a tool tip "
       "(%lu of %lu without)",
       (unsigned long)unexplained, (unsigned long)[symbols count]);

  /* --- the menus --- */
  AppDelegate *delegate = [[AppDelegate alloc] init];
  [delegate buildMenu];
  NSMenu *menu = [NSApp mainMenu];
  NSDictionary *expected = @{
    @"Add Title": @"y",
    @"Add Transition...": @"t",
    @"Play/Pause": @"l",
    @"Show Inspector": @"I",
    @"Focus Media Browser": @"B"
  };
  for (NSString *title in expected)
    {
      NSMenuItem *item = findItem(menu, title);
      PASS(item != nil && [[item keyEquivalent] isEqualToString:
                                                 expected[title]],
           "%s is in the menus with a key", [title UTF8String]);
      PASS(item != nil && [delegate respondsToSelector: [item action]],
           "and does something");
    }
  PASS(findItem(menu, @"Trim Start to Playhead") != nil
       && findItem(menu, @"Trim End to Playhead") != nil
       && findItem(menu, @"Nudge Left") != nil
       && findItem(menu, @"Nudge Right") != nil
       && findItem(menu, @"Rename Media...") != nil,
       "the timeline's own keys are listed in the menus too");

  [delegate release];
  [document close];
  [document release];
  [[NSFileManager defaultManager] removeItemAtPath: storeDir error: NULL];
  [arp release];
  return 0;
}
