/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The menu bar lists everything the application can do, so every item has
 * to lead somewhere, no key may mean two things, the menu of a clip must
 * be a part of the Clip menu, and the guide in the Help menu may only name
 * items that are there. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "AppDelegate.h"
#import "MainWindowController.h"
#import "TimelineController.h"
#import "VEClipMenu.h"
#import "VEGlossary.h"
#import "VEHelpPanel.h"
#import "VETransitionModel.h"
#import "VERecoveryStore.h"
#import "VideoDocument.h"
#include <unistd.h>

@interface AppDelegate (Tested)
- (void)buildMenu;
@end

/* Every item below a menu that is no separator, with the titles that lead
 * to it: @[ item, path ]. */
static void collect(NSMenu *menu, NSArray *path, NSMutableArray *into)
{
  for (NSMenuItem *item in [menu itemArray])
    {
      if ([item isSeparatorItem])
        continue;
      NSArray *here = [path arrayByAddingObject: [item title]];
      [into addObject: @[ item, here ]];
      if ([item submenu] != nil)
        collect([item submenu], here, into);
    }
}

static NSArray *itemsIn(NSMenu *menu)
{
  NSMutableArray *items = [NSMutableArray array];
  collect(menu, @[], items);
  return items;
}

static NSString *joined(NSArray *path)
{
  return [path componentsJoinedByString: @" > "];
}

/* What an item means, without its title. */
static NSString *meaning(NSMenuItem *item)
{
  return [NSString stringWithFormat: @"%@ %ld %@",
    NSStringFromSelector([item action]), (long)[item tag],
    [item representedObject]];
}

/* All of German. A part that can be left out of the build has a table of its
 * own beside the common one. */
static NSDictionary *germanTable(void)
{
  NSMutableDictionary *table = [NSMutableDictionary dictionary];
  NSString *folder = @"../../German.lproj";
  for (NSString *file in [[NSFileManager defaultManager]
         contentsOfDirectoryAtPath: folder error: NULL])
    if ([[file pathExtension] isEqualToString: @"strings"])
      [table addEntriesFromDictionary: [[NSString stringWithContentsOfFile:
          [folder stringByAppendingPathComponent: file]
          encoding: NSUTF8StringEncoding error: NULL]
        propertyListFromStringsFileFormat]];
  return table;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  AppDelegate *delegate = [[AppDelegate alloc] init];
  [delegate buildMenu];
  NSMenu *mainMenu = [NSApp mainMenu];

  VideoDocument *document = [VideoDocument new];
  NSString *storePath = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-audit-%d", (int)getpid()]];
  VERecoveryStore *store =
    [[VERecoveryStore alloc] initWithDirectory: storePath];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];
  MainWindowController *window = document.mainWindowController;

  /* --- order of the menu bar --- */
  /* AppKit puts the application's own menu in front. */
  NSMutableArray *bar = [NSMutableArray array];
  for (NSMenuItem *item in [mainMenu itemArray])
    [bar addObject: [item title]];
  PASS([joined(bar) hasSuffix: @"VideoEdit > File > Edit > Clip > Timeline > "
             @"Playback > View > Window > Help"], "the menus are in place");

  /* --- every item leads somewhere --- */
  NSArray *all = itemsIn(mainMenu);
  NSMutableArray *dead = [NSMutableArray array];
  NSMutableArray *twice = [NSMutableArray array];
  NSMutableArray *untranslated = [NSMutableArray array];
  NSMutableDictionary *keys = [NSMutableDictionary dictionary];
  NSDictionary *german = germanTable();
  for (NSArray *entry in all)
    {
      NSMenuItem *item = entry[0];
      NSString *path = joined(entry[1]);
      if ([item submenu] == nil)
        {
          SEL action = [item action];
          BOOL answered = action != NULL
            && ([item target] != nil
                  ? [[item target] respondsToSelector: action]
                  : ([delegate respondsToSelector: action]
                     || [NSApp respondsToSelector: action]
                     || [NSWindow instancesRespondToSelector: action]));
          if (!answered && ![entry[1][1] isEqualToString: @"Open Recent"])
            [dead addObject: path];
        }

      NSString *key = [item keyEquivalent];
      if ([key length] > 0)
        {
          BOOL shift = ([item keyEquivalentModifierMask] & NSShiftKeyMask) != 0
                       || ![key isEqualToString: [key lowercaseString]];
          NSString *stroke = [NSString stringWithFormat: @"%d %@", shift,
                                       [key lowercaseString]];
          if (keys[stroke] != nil)
            [twice addObject: [NSString stringWithFormat: @"%@ and %@",
                                        keys[stroke], path]];
          keys[stroke] = path;
        }

      NSString *title = [item title];
      BOOL angle = [title hasPrefix: @"Angle "];
      if (german[title] == nil && !angle
          && !([title hasSuffix: @"..."]
               && german[[title substringToIndex: [title length] - 3]] != nil)
          && ![title isEqualToString: @"VideoEdit"]
          && ![title isEqualToString: [[NSProcessInfo processInfo] processName]]
          && ![entry[1][0] isEqualToString: @"Window"])
        [untranslated addObject: path];
    }
  PASS([all count] > 120, "the menus are full (%lu items)",
       (unsigned long)[all count]);
  PASS([dead count] == 0, "every item has somebody who answers it (not: %s)",
       [[dead componentsJoinedByString: @", "] UTF8String]);
  PASS([twice count] == 0, "no key means two things (%s)",
       [[twice componentsJoinedByString: @", "] UTF8String]);
  PASS([untranslated count] == 0, "every title is translated (not: %s)",
       [[untranslated componentsJoinedByString: @", "] UTF8String]);

  /* --- the clip's own menu is a part of the Clip menu --- */
  NSMenu *clipMenu = [[mainMenu itemWithTitle: @"Clip"] submenu];
  NSMutableDictionary *inClipMenu = [NSMutableDictionary dictionary];
  NSMutableArray *ambiguous = [NSMutableArray array];
  for (NSArray *entry in itemsIn(clipMenu))
    {
      NSMenuItem *item = entry[0];
      if ([item submenu] != nil)
        continue;
      if (inClipMenu[meaning(item)] != nil)
        [ambiguous addObject: joined(entry[1])];
      inClipMenu[meaning(item)] = joined(entry[1]);
    }
  PASS([ambiguous count] == 0,
       "every item of the Clip menu says by itself what it means (not: %s)",
       [[ambiguous componentsJoinedByString: @", "] UTF8String]);

  /* What every application has under Edit is not repeated there. */
  NSMenu *editMenu = [[mainMenu itemWithTitle: @"Edit"] submenu];
  NSSet *fromEdit = [NSSet setWithObjects: @"Copy", @"Paste at Playhead",
                                           @"Duplicate", @"Delete", nil];
  NSMutableSet *inEditMenu = [NSMutableSet set];
  for (NSMenuItem *item in [editMenu itemArray])
    {
      if ([item action] != NULL)
        {
          [inEditMenu addObject: NSStringFromSelector([item action])];
        }
    }
  /* In a text field the item of the Edit menu deletes text. */
  PASS([inEditMenu containsObject: @"delete:"], "Delete is under Edit");
  [inEditMenu addObject: NSStringFromSelector(@selector(deleteSelected:))];
  NSMenu *context = [VEClipMenu contextMenuWithTarget: window];
  NSMutableArray *strangers = [NSMutableArray array];
  NSUInteger shown = 0;
  for (NSArray *entry in itemsIn(context))
    {
      NSMenuItem *item = entry[0];
      if ([item submenu] != nil)
        continue;
      shown++;
      BOOL known = [fromEdit containsObject: [item title]]
        ? [inEditMenu containsObject: NSStringFromSelector([item action])]
        : [inClipMenu[meaning(item)] isEqualToString: joined(entry[1])];
      if (!known
          || [item target] != window
          || ![window respondsToSelector: [item action]]
          || [[item keyEquivalent] length] > 0)
        [strangers addObject: joined(entry[1])];
    }
  PASS(shown > 40 && shown < [inClipMenu count],
       "the clip's menu is a short form (%lu of %lu)", (unsigned long)shown,
       (unsigned long)[inClipMenu count]);
  PASS([strangers count] == 0,
       "and everything in it is in the Clip or Edit menu too (not: %s)",
       [[strangers componentsJoinedByString: @", "] UTF8String]);
  for (NSArray *entry in itemsIn([VEClipMenu speedMenuWithTarget: window]))
    PASS([inClipMenu[meaning(entry[0])] isEqualToString:
           [@"Speed > " stringByAppendingString: [entry[0] title]]],
         "the badge offers %s as well", [[entry[0] title] UTF8String]);

  /* --- the list of keys; t_Controllers_HelpGuide reads the guide --- */
  NSArray *shortcuts = [VEHelpPanel shortcutsInMenu: mainMenu];
  PASS([shortcuts count] == [keys count],
       "every key of the menus is in the list of keys");
  NSDictionary *inWords = @{ @"Command B": @"Split at Playhead",
                             @"Shift Command I": @"Inspector",
                             @"Shift Command Backspace": @"Ripple Delete" };
  for (NSString *key in inWords)
    {
      NSArray *line = [NSArray arrayWithObjects: key, inWords[key], nil];
      PASS([shortcuts containsObject: line], "as %s", [key UTF8String]);
    }

  /* The texts themselves need the window to show them. */
  [[VEHelpPanel sharedPanel] showGuide];
  PASS([[[VEHelpPanel sharedPanel].textView string]
         rangeOfString: @"Clip > Speed > Fast 2x"].length > 0,
       "the guide can be read");
  /* --- the words of the trade are explained --- */
  NSMutableArray *mute = [NSMutableArray array];
  for (NSString *term in @[ @"Reverse", @"Ripple Delete", @"Stabilization",
                            @"Transform", @"Video Fade In", @"Audio Fade Out",
                            @"Normalize Loudness", @"Enhance Voice",
                            @"Keyframe", @"Split",
                            @"Speed", @"Transition", @"In Point" ])
    if ([[VEGlossary explanationOfTerm: term] length] == 0)
      [mute addObject: term];
  for (NSString *transition in [VETransitionModel offeredTransitionIDs])
    {
      NSString *name =
        [VETransitionModel displayNameForTransitionID: transition];
      if ([transition isEqualToString: VETransitionCut])
        name = @"Hard Cut";
      if ([[VEGlossary explanationOfTerm: name] length] == 0)
        [mute addObject: name];
    }
  PASS([mute count] == 0, "the glossary explains them (not: %s)",
       [[mute componentsJoinedByString: @", "] UTF8String]);
  [[VEHelpPanel sharedPanel] showGlossary];
  NSString *glossary = [[VEHelpPanel sharedPanel].textView string];
  PASS([glossary rangeOfString: @"Reverse\nPlays the clip backwards"].length > 0
       && [glossary rangeOfString: @"Audio Fade In"].location
          < [glossary rangeOfString: @"Wipe Right"].location,
       "and Help > Glossary shows it in order");

  [[VEHelpPanel sharedPanel] showKeyboardShortcuts];
  PASS([[[VEHelpPanel sharedPanel].textView string]
         rangeOfString: @"Command B\tSplit at Playhead"].length > 0,
       "and so can the list of keys");
  [[VEHelpPanel sharedPanel].window orderOut: nil];

  /* --- the toolbar --- */
  id <NSToolbarDelegate> toolbar = (id <NSToolbarDelegate>)window;
  NSArray *allowed = [toolbar toolbarAllowedItemIdentifiers: nil];
  for (NSString *identifier in [toolbar toolbarDefaultItemIdentifiers: nil])
    PASS([allowed containsObject: identifier], "%s can be put back",
         [identifier UTF8String]);
  for (NSString *identifier in allowed)
    {
      if ([identifier hasPrefix: @"NSToolbar"])
        continue;
      NSToolbarItem *item = [toolbar toolbar: nil
                       itemForItemIdentifier: identifier
                   willBeInsertedIntoToolbar: NO];
      PASS([window respondsToSelector: [item action]] && [item image] != nil
           && [[item toolTip] length] > 0,
           "the toolbar's %s works", [identifier UTF8String]);
    }

  [document close];
  [document release];
  [delegate release];
  [[NSFileManager defaultManager] removeItemAtPath: storePath error: NULL];
  [arp release];
  return 0;
}
