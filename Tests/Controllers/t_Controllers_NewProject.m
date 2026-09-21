/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Starting a film means choosing its format first (PLAN phase 19): the
 * templates are listed with their name and their frame size, and the
 * project that is made really has the chosen format. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "NewProjectDialogController.h"
#import "VEProjectTemplate.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "AppDelegate.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  NewProjectDialogController *dialog = [NewProjectDialogController new];
  [dialog loadWindow];
  NSTableView *table = [dialog valueForKey: @"tableView"];
  PASS(table != nil, "the dialog has its list of templates");

  NSInteger rows = [dialog numberOfRowsInTableView: table];
  PASS(rows == (NSInteger)[[VEProjectTemplate builtInTemplates] count]
       && rows > 0,
       "with one row per template (%ld)", (long)rows);
  PASS([table selectedRow] == 0,
       "the template Create uses is the one shown selected (row %ld)",
       (long)[table selectedRow]);

  NSTableColumn *column = [[table tableColumns] firstObject];
  NSString *first = [[dialog tableView: table
             objectValueForTableColumn: column
                                   row: 0] description];
  VEProjectTemplate *firstTemplate =
    [[VEProjectTemplate builtInTemplates] firstObject];
  PASS([first rangeOfString: firstTemplate.name].location != NSNotFound,
       "each row names its template (%s)", [first UTF8String]);
  PASS([first rangeOfString: @"1920"].location != NSNotFound
       || [first rangeOfString: @"x"].location != NSNotFound,
       "and says what format it makes");

  /* The description gets a line of its own, wide enough to be read to the
   * end: on one line with name and format it was cut off. */
  {
    NSCell *cell = [column dataCellForRow: 0];
    [cell setObjectValue: first];
    NSSize needed = [cell cellSizeForBounds:
      NSMakeRect(0, 0, [column width], CGFLOAT_MAX)];
    NSArray *lines = [first componentsSeparatedByString: @"\n"];
    PASS([lines count] == 2
         && [[lines lastObject] isEqualToString: firstTemplate.templateDescription],
         "the description is a line of its own");
    PASS(needed.height <= [table rowHeight] + 0.5,
         "and the row is tall enough for both (%.1f in %.1f)",
         needed.height, [table rowHeight]);
  }

  /* Picking a row is what the project is made from. */
  [table selectRow: rows - 1 byExtendingSelection: NO];
  [dialog tableViewSelectionDidChange: nil];
  VEProjectTemplate *last = [[VEProjectTemplate builtInTemplates] lastObject];
  VEProject *project = [dialog createProject];
  PASS(project != nil && project.settings.width == last.width
       && project.settings.height == last.height,
       "the project is made in the chosen format (%dx%d)",
       project.settings.width, project.settings.height);

  /* File > New Project asks before it makes one. */
  AppDelegate *delegate = [AppDelegate new];
  PASS([delegate respondsToSelector: @selector(newDocumentFromTemplate:)],
       "the application can make a project from a template");

  [delegate release];
  [dialog release];
  [arp release];
  return 0;
}
