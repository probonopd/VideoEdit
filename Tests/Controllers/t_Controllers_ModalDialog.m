/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* While a dialog waits for an answer the film behind it is not touched: no
 * menu command and no shortcut reaches it, whatever dialog it is. What the
 * dialog itself needs goes on working. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "AppDelegate.h"
#import "ExportPanel.h"
#import "MainWindowController.h"
#import "MainWindowController+Clips.h"
#import "NewProjectDialogController.h"
#import "TimelineController.h"
#import "VEApplication.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEDurationDialog.h"
#import "VEEditingCommands.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VideoDocument.h"
#include <unistd.h>

@interface ExportPanel (Tested)
- (BOOL)mayReplaceFileAtPath:(NSString *)path;
@end

@interface AppDelegate (Tested)
- (void)buildMenu;
@end

static VideoDocument *document;

static void collect(NSMenu *menu, NSMutableArray<NSMenuItem *> *into)
{
  for (NSMenuItem *item in [menu itemArray])
    if ([item submenu] != nil)
      collect([item submenu], into);
    else if ([item action] != NULL)
      [into addObject: item];
}

static NSArray<NSMenuItem *> *menuItems(void)
{
  NSMutableArray *items = [NSMutableArray array];
  collect([NSApp mainMenu], items);
  return items;
}

static NSMenuItem *itemFor(SEL action)
{
  for (NSMenuItem *item in menuItems())
    if (sel_isEqual([item action], action))
      return item;
  return nil;
}

static BOOL enabled(SEL action)
{
  NSMenuItem *item = itemFor(action);
  [[item menu] update];
  return [item isEnabled];
}

/* The film and what can be undone or done again. */
static NSString *state(void)
{
  return [NSString stringWithFormat: @"%d %d %@",
    [document.commandStack canUndo], [document.commandStack canRedo],
    [document.project plistRepresentation]];
}

static NSEvent *shortcut(NSString *key)
{
  return [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint
    modifierFlags: NSCommandKeyMask timestamp: 0
    windowNumber: [[NSApp modalWindow] windowNumber]
    context: nil characters: key charactersIgnoringModifiers: key
    isARepeat: NO keyCode: 0];
}

/* Looks at the menus while a dialog is up, then ends it. */
@interface Visitor : NSObject
{
@public
  int visits;
}
@end

@implementation Visitor

- (void)wake
{
  [NSApp postEvent: [NSEvent otherEventWithType: NSApplicationDefined
      location: NSZeroPoint modifierFlags: 0 timestamp: 0 windowNumber: 0
      context: nil subtype: 0 data1: 0 data2: 0] atStart: NO];
}

/* The modal loop looks whether it was stopped after an event, and for an
 * event only when it wakes up: the second timer does that. */
- (void)endDialog
{
  [NSApp stopModalWithCode: NSCancelButton];
  [self wake];
  [self performSelector: @selector(wake) withObject: nil afterDelay: 0.1
                inModes: @[ NSModalPanelRunLoopMode ]];
}

- (void)visit:(NSString *)name
{
  const char *dialog = [name UTF8String];
  visits++;
  NSString *before = state();

  /* What may stay: the application itself and the dialog. */
  NSMutableArray *open = [NSMutableArray array];
  for (NSMenuItem *item in menuItems())
    {
      [[item menu] update];
      id target = [NSApp targetForAction: [item action] to: [item target]
                                    from: item];
      if ([item isEnabled] && target != NSApp
          && !([target isKindOfClass: [NSView class]]
               && [target window] == [NSApp modalWindow])
          && target != [NSApp modalWindow])
        [open addObject: NSStringFromSelector([item action])];
    }
  PASS([open count] == 0, "%s: no command of the film can be chosen (%s)",
       dialog, [[open componentsJoinedByString: @", "] UTF8String]);
  PASS([NSApp targetForAction: @selector(terminate:)
          to: [itemFor(@selector(terminate:)) target]
        from: itemFor(@selector(terminate:))] == NSApp,
       "%s: Quit can", dialog);

  /* A menu bar of another process may send what it knew as enabled. */
  for (NSMenuItem *item in menuItems())
    if ([item target] != NSApp && ![NSApp respondsToSelector: [item action]]
        && !sel_isEqual([item action], @selector(performClose:)))
      [NSApp sendAction: [item action] to: [item target] from: item];
  for (NSString *key in @[ @"z", @"b", @"d", @"t", @"m", @"i" ])
    [[NSApp mainMenu] performKeyEquivalent: shortcut(key)];
  PASS_EQUAL(state(), before, "%s: and nothing reaches the film", dialog);

  [self endDialog];
}

/* The text field of the dialog. */
- (void)edit:(VEDurationDialog *)dialog
{
  visits++;
  NSText *editor = [dialog.field currentEditor];
  PASS(editor != nil, "the dialog has a field to type in");
  [NSApp sendAction: @selector(selectAll:) to: nil
               from: itemFor(@selector(selectAll:))];
  PASS([editor selectedRange].length == [[editor string] length],
       "Select All takes what is in the field");
  PASS(enabled(@selector(copy:)) && enabled(@selector(cut:)),
       "Cut and Copy are offered");
  [NSApp sendAction: @selector(cut:) to: nil from: itemFor(@selector(cut:))];
  PASS_EQUAL([editor string], @"", "Cut takes it out");
  [NSApp sendAction: @selector(paste:) to: nil
               from: itemFor(@selector(paste:))];
  PASS_EQUAL([editor string], @"4", "Paste puts it back");
  NSString *before = state();
  [NSApp sendAction: @selector(undo:) to: nil from: itemFor(@selector(undo:))];
  PASS_EQUAL(state(), before, "Undo in the field leaves the film alone");
  [self endDialog];
}

@end

static void during(Visitor *visitor, SEL look, id argument, void (^run)(void))
{
  int before = visitor->visits;
  [visitor performSelector: look withObject: argument afterDelay: 0.3
                   inModes: @[ NSModalPanelRunLoopMode ]];
  run();
  PASS(visitor->visits == before + 1, "the dialog was up");
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [VEApplication sharedApplication];
  NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-modal-%d", (int)getpid()]];
  AppDelegate *delegate = [[AppDelegate alloc] init];
  [NSApp setDelegate: delegate];
  [delegate buildMenu];

  document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory: folder];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];
  [document showWindows];
  VEMediaAsset *photo = [[VEMediaAsset new] autorelease];
  photo.mediaType = VEMediaTypeImage;
  photo.durationSeconds = 4.0;
  [document.project addAsset: photo];
  for (int i = 0; i < 3; i++)
    {
      VEClip *clip = [VEClip clipWithAssetID: photo.uniqueID];
      clip.sourceOut = 4.0;
      [document.commandStack executeCommand: [[[VEAddClipsCommand alloc]
        initWithTimeline: document.project.timeline clips: @[ clip ]]
          autorelease]];
      [clip release];
    }
  [document.commandStack undo];
  MainWindowController *window = document.mainWindowController;
  [document.timelineController refreshAfterModelChange: nil];
  [[window timelineView] setSelectedClipIDs: [NSArray arrayWithObject:
    [document.project.timeline.mainTrack.clips[0] uniqueID]]];
  [document.timelineController setPlayheadTime: 2.0];
  PASS(enabled(@selector(undo:)) && enabled(@selector(redo:))
       && enabled(@selector(splitAtPlayhead:)) && enabled(@selector(delete:)),
       "without a dialog the film can be edited");

  Visitor *visitor = [[Visitor new] autorelease];
  for (NSString *look in @[ @"visit:", @"edit:" ])
    {
      VEDurationDialog *dialog = [[[VEDurationDialog alloc]
        initWithSeconds: 4.0 clipCount: 1 minimum: 0.1 maximum: 9.0 fps: 25.0]
          autorelease];
      BOOL edit = [look isEqualToString: @"edit:"];
      during(visitor, NSSelectorFromString(look),
             edit ? (id)dialog : @"Duration", ^{ [dialog runModal]; });
    }
  during(visitor, @selector(visit:), @"New Project", ^{
    [[[[NewProjectDialogController alloc] init] autorelease] runModal];
  });
  during(visitor, @selector(visit:), @"Export, replacing a file", ^{
    [[ExportPanel sharedPanel] mayReplaceFileAtPath: @"/tmp"];
  });
  during(visitor, @selector(visit:), @"An alert", ^{
    [[NSAlert alertWithMessageText: @"Stop?" defaultButton: @"OK"
      alternateButton: nil otherButton: nil informativeTextWithFormat: @"-"]
        runModal];
  });

  PASS(enabled(@selector(undo:)) && enabled(@selector(splitAtPlayhead:)),
       "after the dialog it can be edited again");
  NSUInteger clips = [document.project.timeline.mainTrack.clips count];
  [NSApp sendAction: @selector(undo:) to: nil from: itemFor(@selector(undo:))];
  PASS([document.project.timeline.mainTrack.clips count] == clips - 1,
       "and Undo undoes");

  [document close];
  [document release];
  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [arp release];
  return 0;
}
