/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What is known about the words of a file grows bit by bit, can go on where
 * it stopped, and is the same after it was written and read. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEProject.h"
#import "VEProject+Speech.h"
#import "VESpeech.h"

static VESpokenWord *word(NSString *text, double start, double end)
{
  return [VESpokenWord wordWithText: text start: start end: end
                         confidence: 0.9];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VESpeech *speech = [[VESpeech new] autorelease];
  PASS([speech.words count] == 0 && !speech.isComplete,
       "at first nothing is known");
  PASS_EQUAL([speech missingInLength: 10.0], (@[ @[ @0.0, @10.0 ] ]),
             "and everything is missing");

  speech = [speech speechByAddingWords: @[ word(@"three", 5.0, 5.5),
                                           word(@"four.", 5.6, 6.0) ]
                              language: @"en" from: 4.0 to: 6.5];
  speech = [speech speechByAddingWords: @[ word(@"one", 0.5, 1.0) ]
                              language: @"de" from: 0.0 to: 2.0];
  PASS([[[speech.words firstObject] text] isEqualToString: @"one"]
       && [speech.words count] == 3, "the words are in the order of time");
  PASS_EQUAL(speech.language, @"en", "the language stays the first one");
  PASS_EQUAL([speech missingInLength: 10.0],
             (@[ @[ @2.0, @4.0 ], @[ @6.5, @10.0 ] ]),
             "what is missing are the parts between");
  speech = [speech speechByAddingWords: @[ word(@"two", 3.0, 3.4) ]
                              language: nil from: 2.0 to: 4.0];
  PASS_EQUAL([speech missingInLength: 10.0], (@[ @[ @6.5, @10.0 ] ]),
             "ranges that touch become one");
  VESpeech *again = [speech speechByAddingWords: @[ word(@"three", 5.0, 5.4) ]
                                       language: nil from: 4.5 to: 6.5];
  PASS([again.words count] == 3,
       "a part that is recognized again replaces what was there");
  PASS([[speech completeSpeech] isComplete]
       && [[[speech completeSpeech] missingInLength: 10.0] count] == 0,
       "a complete one misses nothing");

  PASS([speech indexOfWordAtTime: 0.0] == 0
       && [speech indexOfWordAtTime: 1.0] == 1
       && [speech indexOfWordAtTime: 5.55] == 3
       && [speech indexOfWordAtTime: 9.0] == 4, "words are found by time");

  NSData *data = [NSPropertyListSerialization
    dataWithPropertyList: [speech plist]
                  format: NSPropertyListBinaryFormat_v1_0
                 options: 0 error: NULL];
  VESpeech *read = [VESpeech speechWithPlist:
    [NSPropertyListSerialization propertyListWithData: data options: 0
                                               format: NULL error: NULL]];
  PASS([read.words count] == 4 && [read.words[3] end] == 6.0
       && fabs([read.words[3] confidence] - 0.9) < 1e-6
       && [read.covered isEqual: speech.covered]
       && [read.language isEqualToString: @"en"] && !read.isComplete,
       "it is the same after writing and reading");
  id newer = @{ @"format": @99, @"words": @[], @"covered": @[] };
  id broken = @{ @"format": @1, @"words": @[ @"x" ], @"covered": @[] };
  PASS([VESpeech speechWithPlist: newer] == nil
       && [VESpeech speechWithPlist: @[]] == nil
       && [VESpeech speechWithPlist: broken] == nil,
       "something else is refused");

  PASS([VESpokenWord textEndsSentence: @"done."]
       && [VESpokenWord textEndsSentence: @"\"done?\""]
       && ![VESpokenWord textEndsSentence: @"done,"]
       && ![VESpokenWord textEndsSentence: @""]
       && ![VESpokenWord textEndsSentence: @")"], "sentences end with a mark");
  PASS_EQUAL([VESpokenWord plainText: @"\u00dcber-Haupt!"], @"\u00fcberhaupt",
             "for comparing only letters count, all of them");

  VEProject *project = [[VEProject new] autorelease];
  project.spokenCorrections = @{ @"a": @{ @"500": @"Gershwin" } };
  VEProject *loaded = [[VEProject projectWithPlist:
    [project plistRepresentation]] autorelease];
  PASS_EQUAL(loaded.spokenCorrections, project.spokenCorrections,
             "corrections are saved with the project");
  PASS_EQUAL([[[project copy] autorelease] spokenCorrections],
             project.spokenCorrections, "and copied");
  PASS_EQUAL([project correctedWords], (@[ @"Gershwin" ]),
             "the recognizer can be told to expect them");
  PASS([[[[VEProject new] autorelease] plistRepresentation]
         [@"spoken-corrections"] count] == 0,
       "a project without any has no entry");

  [arp release];
  return 0;
}
