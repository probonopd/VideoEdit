/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The list of missing media has to name the files it is asking about
 * (SPEC 31): an empty list tells the user nothing at all. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VERelinkDialog.h"
#import "VEMediaAsset.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEMediaAsset *asset = [VEMediaAsset new];
  asset.name = @"beach.mp4";
  asset.fileURL = [NSURL fileURLWithPath: @"/gone/beach.mp4"];
  VEMediaAsset *other = [VEMediaAsset new];
  other.name = @"music.wav";
  other.fileURL = [NSURL fileURLWithPath: @"/gone/music.wav"];

  VERelinkDialog *dialog =
    [[VERelinkDialog alloc] initWithAssets: @[ asset, other ]];
  NSTableView *table = [dialog valueForKey: @"tableView"];
  PASS(table != nil, "the dialog has its list");
  PASS([dialog numberOfRowsInTableView: table] == 2,
       "with a row per missing file");

  NSTableColumn *column = [[table tableColumns] firstObject];
  NSString *first = [[dialog tableView: table
             objectValueForTableColumn: column
                                   row: 0] description];
  PASS([first rangeOfString: @"beach.mp4"].location != NSNotFound,
       "the row names the file (%s)", [first UTF8String]);
  PASS([first rangeOfString: @"/gone"].location != NSNotFound,
       "and where it used to be");

  /* Locating a file is offered for the row the user picked. */
  PASS([dialog respondsToSelector: @selector(locateFile:)],
       "a file can be located from the list");

  /* Whoever ignores all files is through with the list. The project's
   * window stays: the application ends with its last window. */
  NSWindow *project = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(0, 0, 100, 100)
              styleMask: NSTitledWindowMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  [project orderFront: nil];
  [dialog orderFront: nil];
  [dialog performSelector: @selector(ignoreAll:) withObject: nil];
  PASS(![dialog isVisible], "Ignore All closes the list");

  [dialog close];
  [dialog release];
  [project release];
  [asset release];
  [other release];
  [arp release];
  return 0;
}
