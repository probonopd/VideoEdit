/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Subtitles can be written in the editor itself, not only imported: one
 * can be put down at the playhead, its words and its times changed and
 * it can be taken out again, all of it undoable. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VESubtitlePanel.h"
#import "VideoDocument.h"
#import "VEProject.h"
#import "VESubtitle.h"
#import "VECommandStack.h"
#import "VERecoveryStore.h"
#include <unistd.h>

#define PASS_NEAR(v, want, desc) \
  do { double v_ = (v), w_ = (want); \
       PASS((v_ > w_ - 1e-6) && (v_ < w_ + 1e-6), \
            "%s (got %.3f want %.3f)", desc, v_, w_); } while (0)

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-subedit-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];

  VESubtitlePanel *panel = [VESubtitlePanel sharedPanel];
  [panel setDocument: document];

  PASS([panel numberOfRowsInTableView: nil] == 0,
       "a film without subtitles shows none");

  [panel addSubtitleAtTime: 5.0];
  PASS([document.project.subtitles count] == 1,
       "one can be put down at the playhead");
  VESubtitle *subtitle = [document.project.subtitles firstObject];
  PASS_NEAR(subtitle.startTime, 5.0, "where the playhead is");
  PASS(subtitle.endTime > subtitle.startTime,
       "and lasts a while (%.3f)", subtitle.endTime - subtitle.startTime);
  PASS([document isDocumentEdited], "which counts as a change");

  [panel setText: @"Good evening" forSubtitleAtIndex: 0];
  PASS_EQUAL([[document.project.subtitles firstObject] text],
             @"Good evening", "its words can be written");

  [panel setStart: 2.0 end: 4.0 forSubtitleAtIndex: 0];
  PASS_NEAR([[document.project.subtitles firstObject] startTime], 2.0,
            "its times can be changed");
  PASS_NEAR([[document.project.subtitles firstObject] endTime], 4.0,
            "both of them");

  /* The row says what it holds. */
  PASS([panel numberOfRowsInTableView: nil] == 1, "the list has a row");
  NSTableView *table = [panel valueForKey: @"tableView"];
  NSMutableString *shown = [NSMutableString string];
  for (NSTableColumn *column in [table tableColumns])
    [shown appendFormat: @"%@ ", [panel tableView: table
                        objectValueForTableColumn: column row: 0]];
  PASS([shown rangeOfString: @"Good evening"].location != NSNotFound,
       "which shows the words (%s)", [shown UTF8String]);
  PASS([shown rangeOfString: @"00:00:02"].location != NSNotFound,
       "and when they are shown");

  [document.commandStack undo];
  PASS_NEAR([[document.project.subtitles firstObject] startTime], 5.0,
            "changing the times can be undone");

  [panel removeSubtitleAtIndex: 0];
  PASS([document.project.subtitles count] == 0, "and one can be taken out");
  [document.commandStack undo];
  PASS([document.project.subtitles count] == 1, "which can be undone too");

  /* A line that was just put down is the one being edited: selected, its
   * times in the fields, even when it sorts before the others. */
  [panel showForDocument: document];
  [panel addSubtitleAtTime: 1.0];
  NSTableView *list = [panel valueForKey: @"tableView"];
  NSTextField *start = [panel valueForKey: @"startField"];
  PASS([list selectedRow] == 0,
       "a new line is selected (row %ld)", (long)[list selectedRow]);
  PASS([[start stringValue] hasPrefix: @"00:00:01"],
       "and its times are ready to be edited (%s)",
       [[start stringValue] UTF8String]);

  /* Without one that is chosen, what is typed is for the next one. */
  NSButton *remove = [panel valueForKey: @"removeButton"];
  PASS([remove isEnabled] && [start isEnabled], "the chosen one can go");
  [list deselectAll: nil];
  [(id)panel tableViewSelectionDidChange: nil];
  PASS(![remove isEnabled] && ![start isEnabled],
       "with none chosen there is nothing to remove or to move");
  [[panel valueForKey: @"textField"] setStringValue: @"Good night"];
  [panel addAtPlayhead: nil];
  NSMutableArray *words = [NSMutableArray array];
  for (VESubtitle *each in document.project.subtitles)
    [words addObject: each.text ?: @""];
  PASS([words containsObject: @"Good night"],
       "words typed first go into the new subtitle");
  [[panel valueForKey: @"window"] orderOut: nil];

  [panel setDocument: nil];
  [document close];
  [document release];
  [[NSFileManager defaultManager] removeItemAtPath:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-subedit-%d", (int)getpid()]] error: NULL];
  [arp release];
  return 0;
}
