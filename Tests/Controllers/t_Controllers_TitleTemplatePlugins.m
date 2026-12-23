/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Title styles can be added like effects (SPEC 40): a template plist in
 * Library/VideoEdit/TitleTemplates joins the built-in styles, and one
 * without an id, or with the id of a style that is already there, is
 * refused. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETitleTemplate.h"
#include <unistd.h>

static NSString *Directory(void)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-titles-%d", (int)getpid()]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  NSUInteger builtIn = [[VETitleTemplate allTemplates] count];
  PASS(builtIn > 0, "the built-in styles are there (%lu)",
       (unsigned long)builtIn);

  [[NSFileManager defaultManager] createDirectoryAtPath: Directory()
                            withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  [@{ @"templateID": @"plugin.neon", @"name": @"Neon",
      @"fontSize": @72, @"textColorHex": @"#00FFCC",
      @"alignment": @"center" }
    writeToFile: [Directory() stringByAppendingPathComponent: @"neon.plist"]
     atomically: YES];
  [@{ @"name": @"No id" }
    writeToFile: [Directory() stringByAppendingPathComponent: @"broken.plist"]
     atomically: YES];
  [@{ @"templateID": @"credits", @"name": @"Fake credits" }
    writeToFile: [Directory() stringByAppendingPathComponent: @"fake.plist"]
     atomically: YES];

  NSUInteger added = [VETitleTemplate addTemplatesFromDirectory: Directory()];
  PASS(added == 1, "the one good style is taken (%lu)", (unsigned long)added);
  PASS([[VETitleTemplate allTemplates] count] == builtIn + 1,
       "and offered next to the built-in ones");
  PASS_EQUAL([VETitleTemplate templateWithID: @"plugin.neon"].name, @"Neon",
             "under its own name");
  PASS(![[VETitleTemplate templateWithID: @"credits"].name
          isEqualToString: @"Fake credits"],
       "a style cannot replace a built-in one");

  [[NSFileManager defaultManager] removeItemAtPath: Directory() error: NULL];
  [arp release];
  return 0;
}
