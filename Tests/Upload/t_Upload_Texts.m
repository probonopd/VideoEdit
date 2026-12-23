/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The texts of the upload are in a table of their own, so that a build
 * without the upload has none of them: every text must be in the English
 * and the German table with the same placeholders. And an assistant is
 * offered nothing of the upload, neither the action nor the token. */

#import "Testing.h"
#import <Foundation/Foundation.h>

static NSDictionary *Table(NSString *language)
{
  NSString *text = [NSString stringWithContentsOfFile:
    [NSString stringWithFormat: @"../../%@.lproj/Upload.strings", language]
    encoding: NSUTF8StringEncoding error: NULL];
  return [text propertyListFromStringsFileFormat];
}

static NSArray *Sources(NSArray *directories, NSString *prefix)
{
  NSMutableArray *paths = [NSMutableArray array];
  for (NSString *directory in directories)
    for (NSString *file in [[NSFileManager defaultManager]
           contentsOfDirectoryAtPath: directory error: NULL])
      if ([file hasSuffix: @".m"] && (prefix == nil || [file hasPrefix: prefix]))
        [paths addObject: [directory stringByAppendingPathComponent: file]];
  return paths;
}

/* The keys marked with UL() in the sources of the upload. */
static NSSet *Keys(void)
{
  NSMutableSet *keys = [NSMutableSet set];
  NSRegularExpression *call = [NSRegularExpression
    regularExpressionWithPattern:
      @"\\bUL\\(\\s*(@\"(?:[^\"\\\\]|\\\\.)*\"(?:\\s*@?\"(?:[^\"\\\\]|\\\\.)*\")*)\\s*\\)"
                         options: 0 error: NULL];
  NSRegularExpression *piece = [NSRegularExpression
    regularExpressionWithPattern: @"\"((?:[^\"\\\\]|\\\\.)*)\""
                         options: 0 error: NULL];
  /* And the few in the shared windows and the menu. */
  NSArray *shared = @[ @"../../Panels/ExportPanel.m",
                       @"../../Panels/VEPreferencesPanel.m",
                       @"../../Panels/VEHelpPanel.m",
                       @"../../Controllers/AppDelegate.m",
                       /* The live stream. */
                       @"../../Panels/VECapturePanel.m",
                       @"../../Workers/VELiveSender.m" ];
  shared = [shared arrayByAddingObjectsFromArray:
    Sources(@[ @"../../Upload", @"../../Panels" ], @"VELive")];
  for (NSString *path in [Sources(@[ @"../../Upload", @"../../Panels" ],
                                  @"VEUpload")
         arrayByAddingObjectsFromArray: shared])
    {
      NSString *source = [NSString stringWithContentsOfFile: path
        encoding: NSUTF8StringEncoding error: NULL];
      for (NSTextCheckingResult *m in
             [call matchesInString: source options: 0
                             range: NSMakeRange(0, [source length])])
        {
          NSString *literal = [source substringWithRange: [m rangeAtIndex: 1]];
          NSMutableString *key = [NSMutableString string];
          for (NSTextCheckingResult *p in
                 [piece matchesInString: literal options: 0
                                  range: NSMakeRange(0, [literal length])])
            [key appendString: [literal substringWithRange: [p rangeAtIndex: 1]]];
          [key replaceOccurrencesOfString: @"\\\"" withString: @"\""
                                  options: 0
                                    range: NSMakeRange(0, [key length])];
          [key replaceOccurrencesOfString: @"\\n" withString: @"\n"
                                  options: 0
                                    range: NSMakeRange(0, [key length])];
          [keys addObject: key];
        }
    }
  return keys;
}

static NSArray *Placeholders(NSString *text)
{
  NSRegularExpression *pattern = [NSRegularExpression
    regularExpressionWithPattern: @"%(?:\\.\\d+)?(?:l|ll)?[@dufs]"
                         options: 0 error: NULL];
  NSMutableArray *found = [NSMutableArray array];
  for (NSTextCheckingResult *m in
         [pattern matchesInString: text options: 0
                            range: NSMakeRange(0, [text length])])
    [found addObject: [text substringWithRange: [m range]]];
  return found;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("Texts of the upload")
  NSDictionary *english = Table(@"English");
  NSDictionary *german = Table(@"German");
  NSSet *keys = Keys();
  PASS([keys count] > 50, "the sources of the upload mark their texts");
  PASS(english != nil && german != nil, "both tables can be read");

  NSUInteger missing = 0;
  for (NSString *key in keys)
    for (NSDictionary *table in @[ english ?: @{}, german ?: @{} ])
      if ([table objectForKey: key] == nil)
        {
          missing++;
          NSLog(@"not in the %@ table: %@",
                table == english ? @"English" : @"German", key);
        }
  PASS(missing == 0, "every text is in the English and the German table");

  NSUInteger stale = 0;
  NSUInteger different = 0;
  NSUInteger same = 0;
  for (NSString *key in german)
    {
      if (![keys containsObject: key])
        {
          stale++;
          NSLog(@"in the table but not in the sources: %@", key);
        }
      NSString *translation = [german objectForKey: key];
      if (![Placeholders(key) isEqual: Placeholders(translation)])
        {
          different++;
          NSLog(@"placeholders differ: %@", key);
        }
      /* YouTube's own German name of this category. */
      if ([translation isEqual: key] && [key length] > 12
          && ![key isEqual: @"Film & Animation"])
        same++;
    }
  PASS(stale == 0, "the tables hold no text that nothing shows");
  PASS(different == 0, "a translation keeps the placeholders and their order");
  PASS(same == 0, "German texts are German");
  PASS([[english allKeys] count] == [[german allKeys] count],
       "both tables have the same texts");
  PASS([[german objectForKey: @"Upload"] rangeOfString: @"Hochladen"].location
         != NSNotFound, "umlauts and words survive reading the table");

  /* The main table has nothing of it, or a build without the upload
   * would carry the texts along. */
  NSUInteger leaked = 0;
  for (NSString *language in @[ @"English", @"German" ])
    {
      NSString *text = [NSString stringWithContentsOfFile:
        [NSString stringWithFormat: @"../../%@.lproj/Localizable.strings",
                  language] encoding: NSUTF8StringEncoding error: NULL];
      /* "YouTube Intro" is a title style and was there before. */
      text = [text stringByReplacingOccurrencesOfString: @"YouTube Intro"
                                             withString: @""];
      text = [text stringByReplacingOccurrencesOfString: @"YouTube-Intro"
                                             withString: @""];
      if ([text rangeOfString: @"YouTube"].location != NSNotFound
          || [text rangeOfString: @"Google"].location != NSNotFound)
        leaked++;
    }
  PASS(leaked == 0, "the main tables do not mention YouTube");

  /* What an assistant is offered. */
  NSUInteger offered = 0;
  for (NSString *path in [Sources(@[ @"../../Agent" ], nil)
         arrayByAddingObjectsFromArray: @[ @"../../Agent/videoedit-mcp",
                                           @"../../Agent/videoeditctl" ]])
    {
      NSString *source = [[NSString stringWithContentsOfFile: path
        encoding: NSUTF8StringEncoding error: NULL] lowercaseString];
      if (source == nil)
        PASS(NO, "%s can be read", [path UTF8String]);
      for (NSString *word in @[ @"youtube", @"veupload", @"refresh_token",
                                @"refreshtoken", @"account.plist",
                                /* The live stream. */
                                @"velive", @"rtmp", @"stream key",
                                @"streamkey", @"recordandstream",
                                @"live-key", @"ffpreset" ])
        if ([source rangeOfString: word].location != NSNotFound)
          {
            offered++;
            NSLog(@"%@ mentions %@", path, word);
          }
    }
  PASS(offered == 0,
       "nothing of the upload is in what an assistant can call or read");
  END_SET("Texts of the upload")
  [pool release];
  return 0;
}
