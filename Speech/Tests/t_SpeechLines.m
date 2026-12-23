/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "Testing.h"
#import "SpeechTestSupport.h"

#include <locale.h>

int main(void)
{
  @autoreleasepool
    {
      START_SET("fields")
        NSArray *fields = @[ @"word", @"a\tb", @"c\nd\r", @"e\\tf", @"",
                             @"gr\u00fc\u00dfe \u2014 \U0001F600", @"\\" ];
        NSString *line = SRLineFromFields(fields);
        PASS([line rangeOfString: @"\n"].location == NSNotFound,
             "a line end inside of a field does not end the line")
        PASS_EQUAL_TO(SRFieldsFromLine(line), fields,
                      "fields arrive as they were sent");
        PASS_EQUAL_TO(line, @"word\ta\\tb\tc\\nd\\r\te\\\\tf\t\t"
          @"gr\u00fc\u00dfe \u2014 \U0001F600\t\\\\", "the line itself");
        PASS_EQUAL_TO(SRFieldsFromLine(@""), @[ @"" ], "an empty line");
      END_SET("fields")

      START_SET("seconds")
        /* The number has a point where the language has a comma. */
        setlocale(LC_ALL, "de_DE.UTF-8");
        PASS_EQUAL_TO(SRTextFromSeconds(1234.5678), @"1234.568", "rounded");
        PASS_EQUAL_TO(SRTextFromSeconds(0.0), @"0.000", "nothing");
        PASS_EQUAL_TO(SRTextFromSeconds(59.9996), @"60.000", "carried over");
        PASS_EQUAL_TO(SRTextFromSeconds(-0.0001), @"0.000", "no minus zero");
        double seconds = 0.0;
        PASS(SRSecondsFromText(@"1234.568", &seconds)
             && fabs(seconds - 1234.568) < 1e-9, "read back")
        PASS(!SRSecondsFromText(@"1,5", &seconds)
             && !SRSecondsFromText(@"", &seconds)
             && !SRSecondsFromText(@".", &seconds)
             && !SRSecondsFromText(@"nan", &seconds)
             && !SRSecondsFromText(@"1.5.2", &seconds), "what is no number")
        setlocale(LC_ALL, "C");
      END_SET("seconds")

      START_SET("checksum")
        NSString *path = TestPath(@"data");
        [[NSData data] writeToFile: path atomically: NO];
        PASS_EQUAL_TO(SRChecksumOfFile(path, NULL),
          @"e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
          "nothing");
        [[@"abc" dataUsingEncoding: NSASCIIStringEncoding]
          writeToFile: path atomically: NO];
        PASS_EQUAL_TO(SRChecksumOfFile(path, NULL),
          @"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
          "abc");
        [[@"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
          dataUsingEncoding: NSASCIIStringEncoding]
          writeToFile: path atomically: NO];
        PASS_EQUAL_TO(SRChecksumOfFile(path, NULL),
          @"248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
          "56 letters, where the length needs a block of its own");
        NSMutableData *million = [NSMutableData dataWithLength: 1000000];
        memset([million mutableBytes], 'a', [million length]);
        [million writeToFile: path atomically: NO];
        PASS_EQUAL_TO(SRChecksumOfFile(path, NULL),
          @"cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0",
          "a million letters");
        BOOL stop = YES;
        PASS(SRChecksumOfFile(path, &stop) == nil, "it can be stopped")
        PASS(SRChecksumOfFile(@"/nowhere", NULL) == nil, "no file")
      END_SET("checksum")

      START_SET("property lists")
        SRWord *word = [[[SRWord alloc] initWithText: @"Hallo," start: 1.25
          end: 1.5 confidence: 0.75] autorelease];
        SRSegment *segment = [[[SRSegment alloc] initWithText: @"Hallo, Welt."
          start: 1.25 end: 2.5 language: @"de" words: @[ word ]] autorelease];
        NSData *data = [NSPropertyListSerialization
          dataWithPropertyList: [segment plist]
          format: NSPropertyListXMLFormat_v1_0 options: 0 error: NULL];
        id plist = [NSPropertyListSerialization propertyListWithData: data
          options: NSPropertyListImmutable format: NULL error: NULL];
        PASS_EQUAL_TO([SRSegment segmentWithPlist: plist], segment,
                      "a sentence comes back from a file");
        PASS([SRSegment segmentWithPlist: @[]] == nil
             && [SRSegment segmentWithPlist: nil] == nil
             && [SRWord wordWithPlist: @{ @"text": @1 }] == nil,
             "something else is no sentence")
        NSMutableDictionary *broken =
          [[[segment plist] mutableCopy] autorelease];
        broken[@"words"] = @[ @"Hallo" ];
        PASS([SRSegment segmentWithPlist: broken] == nil,
             "nor is one with something else among its words")
      END_SET("property lists")

      START_SET("texts")
        /* Every error sentence is listed for the translators. */
        NSString *listed = [NSString stringWithContentsOfFile:
          @"../SpeechTexts.strings" encoding: NSUTF8StringEncoding error: NULL];
        NSUInteger found = 0;
        for (NSString *name in @[ @"SRDownload.m", @"SRModel.m",
                                  @"SRRecognizer.m" ])
          {
            NSString *source = [NSString stringWithContentsOfFile:
              [@".." stringByAppendingPathComponent: name]
              encoding: NSUTF8StringEncoding error: NULL];
            for (NSString *part in [source componentsSeparatedByString: @"@\""])
              {
                NSString *text = [part componentsSeparatedByString: @"\""][0];
                if (![text hasPrefix: @"The speech"]
                    && ![text hasPrefix: @"The sound"]
                    && ![text hasPrefix: @"There is not"]
                    && ![text hasPrefix: @"Speech rec"]
                    && ![text hasPrefix: @"The download"])
                  continue;
                found++;
                if ([listed rangeOfString: text].location == NSNotFound)
                  {
                    NSLog(@"not listed: %@", text);
                    PASS(NO, "a text is not in SpeechTexts.strings")
                  }
              }
          }
        PASS(found >= 12, "the texts of the errors are listed")
      END_SET("texts")
      RemoveTestFolder();
    }
  return 0;
}
