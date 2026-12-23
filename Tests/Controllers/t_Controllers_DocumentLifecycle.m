/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Projects come and go like in other editors: the Window menu lists the
 * open project windows, closing a project frees it, and opening a file
 * replaces the empty Untitled project the application started with, as
 * long as nothing was done in it. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "AppDelegate.h"
#import "VEDocumentController.h"
#import "VideoDocument.h"
#import "TimelineController.h"
#import "MainWindowController.h"
#import "VEProject.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VERecoveryStore.h"
#include <unistd.h>

@interface AppDelegate (Testing)
- (void)buildMenu;
- (void)createNewDocument;
@end

static NSString *TemporaryPath(NSString *name)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-lifecycle-%d-%@", (int)getpid(), name]];
}

/* Keeps edits in tests out of the user's own recovery records. */
static void UseTemporaryRecovery(VideoDocument *document)
{
  VERecoveryStore *store =
    [[VERecoveryStore alloc] initWithDirectory: TemporaryPath(@"recovery")];
  document.recoveryStore = store;
  [store release];
}

static NSURL *WrittenProject(NSString *name)
{
  NSURL *url = [NSURL fileURLWithPath:
    TemporaryPath([name stringByAppendingPathExtension: @"veproject"])];
  VEProject *project = [[VEProject alloc] init];
  [project writeToURL: url error: NULL];
  [project release];
  return url;
}

static VideoDocument *UntitledDocument(NSDocumentController *dc)
{
  for (NSDocument *d in [dc documents])
    {
      if ([d fileURL] == nil)
        return (VideoDocument *)d;
    }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* The application's own document controller is created first, so it is
   * the shared one, as in the application. */
  NSDocumentController *dc = [VEDocumentController sharedDocumentController];
  [NSApplication sharedApplication];
  PASS([dc isKindOfClass: [VEDocumentController class]],
       "the shared document controller is VideoEdit's");

  AppDelegate *delegate = [[AppDelegate alloc] init];
  [delegate buildMenu];
  NSMenuItem *windowItem =
    (NSMenuItem *)[[NSApp mainMenu] itemWithTitle: @"Window"];
  PASS(windowItem != nil && [NSApp windowsMenu] == [windowItem submenu],
       "the Window menu lists the open windows");
  NSMenu *fileMenu = [[[NSApp mainMenu] itemWithTitle: @"File"] submenu];
  NSMenuItem *closeItem = (NSMenuItem *)[fileMenu itemWithTitle: @"Close"];
  PASS(closeItem != nil && [closeItem action] == @selector(performClose:)
       && [[closeItem keyEquivalent] isEqualToString: @"w"],
       "File > Close (Cmd+W) closes the front window");

  /* Shortcuts the spec asks for, so none of them goes missing again. */
  NSDictionary *expected = @{
    @"Undo": @"z", @"Redo": @"Z", @"Cut": @"x", @"Copy": @"c",
    @"Paste": @"v", @"Duplicate": @"d", @"Select All": @"a",
    @"Deselect All": @"A"
  };
  NSMenu *editMenu = [[[NSApp mainMenu] itemWithTitle: @"Edit"] submenu];
  for (NSString *title in expected)
    {
      NSMenuItem *item = (NSMenuItem *)[editMenu itemWithTitle: title];
      PASS(item != nil
           && [[item keyEquivalent] isEqualToString: expected[title]],
           "Edit > %s has its shortcut", [title UTF8String]);
    }

  PASS([fileMenu itemWithTitle: @"Archive Project..."] != nil
       && [delegate respondsToSelector: @selector(archiveProject:)],
       "File > Archive Project puts a film and its media in one file");

  /* No two menu items may claim the same shortcut, or one of them never
   * reaches the user. */
  {
    NSMutableDictionary *seen = [NSMutableDictionary dictionary];
    NSMutableArray *queue =
      [NSMutableArray arrayWithArray: [[NSApp mainMenu] itemArray]];
    NSMutableArray *clashes = [NSMutableArray array];
    while ([queue count] > 0)
      {
        NSMenuItem *item = (NSMenuItem *)[queue objectAtIndex: 0];
        [queue removeObjectAtIndex: 0];
        if ([item submenu] != nil)
          [queue addObjectsFromArray: [[item submenu] itemArray]];
        NSString *key = [item keyEquivalent];
        if ([key length] == 0)
          continue;
        /* An upper case letter means the shift key, whether or not the
         * item's mask says so; both spellings show up as one shortcut. */
        NSUInteger mask = [item keyEquivalentModifierMask];
        if (![key isEqualToString: [key lowercaseString]])
          mask |= NSEventModifierFlagShift;
        NSString *shortcut =
          [[NSNumber numberWithUnsignedLong: (unsigned long)mask]
            stringValue];
        shortcut = [shortcut stringByAppendingString: [key lowercaseString]];
        NSString *other = seen[shortcut];
        if (other != nil)
          [clashes addObject:
            [[other stringByAppendingString: @" and "]
              stringByAppendingString: [item title]]];
        else
          seen[shortcut] = [item title];
      }
    PASS([clashes count] == 0, "every shortcut belongs to one menu item (%s)",
         [[clashes componentsJoinedByString: @", "] UTF8String]);
  }

  /* A menu item whose action nothing in the application implements is
   * grey forever, whatever the user selects. */
  {
    NSMutableArray *queue =
      [NSMutableArray arrayWithArray: [[NSApp mainMenu] itemArray]];
    NSMutableArray *dead = [NSMutableArray array];
    NSDocumentController *dc = [NSDocumentController sharedDocumentController];
    while ([queue count] > 0)
      {
        NSMenuItem *item = (NSMenuItem *)[queue objectAtIndex: 0];
        [queue removeObjectAtIndex: 0];
        if ([item submenu] != nil)
          {
            [queue addObjectsFromArray: [[item submenu] itemArray]];
            continue;
          }
        SEL action = [item action];
        if (action == NULL)
          continue;
        if (![[item target] respondsToSelector: action]
            && ![delegate respondsToSelector: action]
            && ![NSApp respondsToSelector: action]
            && ![dc respondsToSelector: action]
            && ![MainWindowController instancesRespondToSelector: action]
            && ![VideoDocument instancesRespondToSelector: action]
            && ![NSWindow instancesRespondToSelector: action])
          [dead addObject: [item title]];
      }
    PASS([dead count] == 0,
         "every menu item has an action the application answers (%s)",
         [[dead componentsJoinedByString: @", "] UTF8String]);
  }

  /* Menu items whose action nothing implements stay grey forever. */
  PASS([delegate respondsToSelector: @selector(toggleFullScreen:)],
       "View > Enter Full Screen has an action that exists");

  /* --- closing a project frees it --- */
  {
    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    [delegate createNewDocument];
    VideoDocument *document = UntitledDocument(dc);
    UseTemporaryRecovery(document);
    PASS(document != nil && [[document windowControllers] count] == 1,
         "a new project has its window");
    [document close];
    [inner release];
    PASS([[dc documents] count] == 0,
         "closing the project window closes the project without a crash");
  }

  /* --- the user closes the window: the project is really gone --- */
  {
    /* It used to stay registered with its unsaved changes, so the
     * application asked again about a film the user had just discarded. */
    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    [delegate createNewDocument];
    VideoDocument *document = UntitledDocument(dc);
    UseTemporaryRecovery(document);
    [[document.mainWindowController window] performClose: nil];
    PASS([[dc documents] count] == 0,
         "closing the window with the mouse closes the project");
    [inner release];
  }

  /* --- an edit still being shown when the project closes --- */
  {
    /* The interface follows an edit a moment later; that moment can come
     * after the project was closed. */
    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    [delegate createNewDocument];
    VideoDocument *document = UntitledDocument(dc);
    UseTemporaryRecovery(document);
    TimelineController *timeline = [document.timelineController retain];
    [timeline refreshAfterModelChange: nil];
    [document close];
    [inner release];
    PASS(timeline.document == nil,
         "what outlives a closed project no longer refers to it");
    PASS_RUNS(({
      [[NSRunLoop currentRunLoop]
        runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
      [timeline release];
    }), "an update still due when a project closes does no harm");
  }

  /* --- opening a file replaces the untouched Untitled project --- */
  {
    [delegate createNewDocument];
    VideoDocument *untitled = UntitledDocument(dc);
    UseTemporaryRecovery(untitled);
    NSRect untitledFrame = [[untitled.mainWindowController window] frame];

    NSURL *url = WrittenProject(@"film");
    VideoDocument *opened =
      [dc openDocumentWithContentsOfURL: url display: YES error: NULL];
    UseTemporaryRecovery(opened);
    PASS(opened != nil && [[dc documents] count] == 1
         && [[dc documents] firstObject] == opened,
         "the opened project replaces the empty Untitled one");
    PASS(NSEqualRects([[opened.mainWindowController window] frame],
                      untitledFrame),
         "the opened project takes the Untitled window's place");

    NSURL *second = WrittenProject(@"second");
    [dc openDocumentWithContentsOfURL: second display: YES error: NULL];
    PASS([[dc documents] count] == 2,
         "a second file opens beside a real project");
    for (NSDocument *d in [[dc documents] copy])
      [d close];
  }

  /* --- ...but never an Untitled project that has work in it --- */
  {
    [delegate createNewDocument];
    VideoDocument *untitled = UntitledDocument(dc);
    UseTemporaryRecovery(untitled);
    VEAddTrackCommand *edit =
      [[VEAddTrackCommand alloc] initWithTimeline: untitled.project.timeline
                                             kind: VETrackKindOverlay
                                        mediaType: VETrackMediaTypeVideo];
    [untitled.commandStack executeCommand: edit];
    [edit release];

    VideoDocument *opened =
      [dc openDocumentWithContentsOfURL: WrittenProject(@"third")
                                display: YES
                                  error: NULL];
    UseTemporaryRecovery(opened);
    PASS([[dc documents] count] == 2
         && [[dc documents] containsObject: untitled],
         "an edited Untitled project stays open");
  }

  [[NSFileManager defaultManager] removeItemAtPath: TemporaryPath(@"recovery")
                                             error: NULL];
  for (NSString *name in @[ @"film", @"second", @"third" ])
    [[NSFileManager defaultManager]
      removeItemAtPath: TemporaryPath([name stringByAppendingPathExtension:
                                                @"veproject"])
                 error: NULL];
  [delegate release];
  [arp release];
  return 0;
}
