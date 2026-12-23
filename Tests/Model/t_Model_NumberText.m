/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Numbers as the user reads and types them. */

#import <Foundation/Foundation.h>
#import <ObjectTesting.h>
#import "VENumberText.h"
#import "VETimecode.h"

/* What is selected after a double click on the word that begins with what
 * the user clicked. */
static NSString *selected(NSString *text, NSString *word)
{
  return [text substringWithRange:
    [VENumberText rangeOfNumberInString: text
                            clickedWord: [text rangeOfString: word]]];
}

int main(void)
{
  @autoreleasepool
    {
      PASS_EQUAL(([VENumberText decimalSeparator]), @".",
                 "a language that says nothing has the point");
      PASS_EQUAL(([VENumberText stringWithFormat: @"%.1f dB", 1.5]), @"1.5 dB",
                 "and shows it");

      [VENumberText setDecimalSeparator: @","];
      PASS_EQUAL(([VENumberText stringWithFormat: @"%.1f dB", -1.5]),
                 @"-1,5 dB", "with a comma where the language has one");
      PASS_EQUAL(([VENumberText stringWithFormat: @"%.3gx", 1.5]), @"1,5x",
                 "in every format");
      PASS_EQUAL(([VENumberText stringWithFormat: @"%.3gx", 2.0]), @"2x",
                 "only when there are decimals");
      PASS_EQUAL(([VENumberText stringWithFormat: @"%.0f of 1.%@", 12345.6,
                               @"a.5"]), @"12346 of 1.a.5",
                 "and only in the numbers");
      PASS_EQUAL(([NSString stringWithFormat: @"%.1f", 1.5]), @"1.5",
                 "what goes into files keeps the point");
      for (NSString *text in @[ @"1,5", @"1.5", @" 1,5 dB", @"1.5x" ])
        PASS([VENumberText doubleFromString: text] == 1.5,
             "\"%s\" is one and a half", [text UTF8String]);
      PASS([VETimecode secondsFromString: @"1,5" fps: 25.0] == 1.5
           && [VETimecode secondsFromString: @"1.5" fps: 25.0] == 1.5,
           "seconds are typed with either too");
      [VENumberText setDecimalSeparator: nil];
      PASS([VENumberText doubleFromString: @"-1,5"] == -1.5,
           "the comma is understood in every language");
      PASS([VENumberText numberFromString: @"dB"] == nil
           && [VENumberText doubleFromString: @""] == 0.0,
           "what is no number is none");

      PASS_EQUAL(selected(@"1.25", @"25"), @"1.25",
                 "a double click takes the whole number");
      PASS_EQUAL(selected(@"1,25x", @"25x"), @"1,25", "without its unit");
      PASS_EQUAL(selected(@"-6.0 dB", @"6"), @"-6.0", "with its sign");
      PASS_EQUAL(selected(@"-6.0 dB", @"dB"), @"dB", "or the unit alone");
      PASS_EQUAL(selected(@"29.97", @"."), @"29.97",
                 "also when the point is hit");
      PASS_EQUAL(selected(@"2003.mov", @"2003"), @"2003",
                 "the name of a file is no number");
      PASS_EQUAL(selected(@"Take 2.5", @"5"), @"5", "nor is any other text");
      PASS_EQUAL(selected(@"00:01:05:10", @"01"), @"01",
                 "the parts of a time are typed one by one");
      PASS_EQUAL(selected(@"4.5.1998", @"5"), @"5", "a date is none");
    }
  return 0;
}
