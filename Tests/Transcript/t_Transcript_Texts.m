/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The texts about speech are in a table of their own, so that a build without
 * it carries none of them. Every one has to be in English and in German, with
 * the same placeholders, and the common table must not have any. */

#import <Foundation/Foundation.h>
#import "Testing.h"

static NSDictionary *table(NSString *language, NSString *name)
{
  NSString *text = [NSString stringWithContentsOfFile:
    [NSString stringWithFormat: @"../../%@.lproj/%@.strings", language, name]
    encoding: NSUTF8StringEncoding error: NULL];
  return [text propertyListFromStringsFileFormat];
}

static NSArray *matches(NSString *pattern, NSString *text, NSUInteger group)
{
  NSRegularExpression *expression = [NSRegularExpression
    regularExpressionWithPattern: pattern options: 0 error: NULL];
  NSMutableArray *found = [NSMutableArray array];
  for (NSTextCheckingResult *match in
         [expression matchesInString: text options: 0
                               range: NSMakeRange(0, [text length])])
    [found addObject: [text substringWithRange: [match rangeAtIndex: group]]];
  return found;
}

/* The texts marked with a macro in the sources of some folders. */
static NSSet *keysMarkedWith(NSString *macro, NSArray *folders)
{
  NSMutableSet *keys = [NSMutableSet set];
  NSString *call = [macro stringByAppendingString:
    @"\\(\\s*(@\"(?:[^\"\\\\]|\\\\.)*\"(?:\\s*@?\"(?:[^\"\\\\]|\\\\.)*\")*)"];
  for (NSString *folder in folders)
    for (NSString *file in [[NSFileManager defaultManager]
           contentsOfDirectoryAtPath: folder error: NULL])
      if ([[file pathExtension] isEqualToString: @"m"])
        for (NSString *literal in matches(call, [NSString
               stringWithContentsOfFile:
                 [folder stringByAppendingPathComponent: file]
               encoding: NSUTF8StringEncoding error: NULL], 1))
          [keys addObject:
            [[matches(@"\"((?:[^\"\\\\]|\\\\.)*)\"", literal, 1)
              componentsJoinedByString: @""]
              stringByReplacingOccurrencesOfString: @"\\\""
                                        withString: @"\""]];
  return keys;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSDictionary *english = table(@"English", @"Transcript");
  NSDictionary *german = table(@"German", @"Transcript");
  NSSet *keys = keysMarkedWith(@"\\b(?:TL|SAID)",
    @[ @"../../Transcript", @"../../Controllers", @"../../Panels",
       @"../../Views", @"../../Agent" ]);
  PASS([keys count] > 40, "the sources mark their texts (%lu)",
       (unsigned long)[keys count]);
  NSMutableArray *missing = [NSMutableArray array];
  NSMutableArray *different = [NSMutableArray array];
  NSMutableArray *english_ = [NSMutableArray array];
  for (NSString *key in keys)
    {
      if (english[key] == nil || german[key] == nil)
        {
          [missing addObject: key];
          continue;
        }
      NSString *holders = @"%(?:\\.\\d+|\\d+)?(?:l|ll)?[@dufs]";
      if (![matches(holders, key, 0) isEqual: matches(holders, german[key], 0)])
        [different addObject: key];
      if ([key length] > 12 && [german[key] isEqualToString: key]
          && [key rangeOfString: @"%"].location == NSNotFound)
        [english_ addObject: key];
    }
  PASS([missing count] == 0, "every text is in both tables (missing: %s)",
       [[missing componentsJoinedByString: @" | "] UTF8String]);
  PASS([different count] == 0, "with the same placeholders (%s)",
       [[different componentsJoinedByString: @" | "] UTF8String]);
  PASS([english_ count] == 0, "German texts are German (%s)",
       [[english_ componentsJoinedByString: @" | "] UTF8String]);
  PASS([english count] == [keys count] && [german count] == [keys count],
       "and no table has a text that nothing shows");

  NSMutableSet *common = [NSMutableSet setWithSet:
    keysMarkedWith(@"\\b_", @[ @"../../Transcript" ])];
  [common minusSet: keysMarkedWith(@"\\b_", @[ @"../../Controllers" ])];
  PASS([common count] == 0,
       "the common table only gives names of menus that are always there");
  NSUInteger leaked = 0;
  for (NSString *language in @[ @"English", @"German" ])
    for (NSString *key in table(language, @"Localizable"))
      for (NSString *word in @[ @"ranscript", @"ecognize Speech",
                                @"peech recognition" ])
        if ([key rangeOfString: word].location != NSNotFound)
          {
            leaked++;
            NSLog(@"in the common table: %@", key);
          }
  PASS(leaked == 0, "and the common table says nothing about speech");
  [arp release];
  return 0;
}
