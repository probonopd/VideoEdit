/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Subtitles belong to the project, not to a clip: they are a list of
 * lines with a time each, read from and written back to the SRT files
 * everyone else uses. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEProject.h"
#import "VESubtitle.h"
#import "VESubtitleFile.h"

#define PASS_NEAR(v, want, desc) \
  do { double v_ = (v), w_ = (want); \
       PASS((v_ > w_ - 1e-6) && (v_ < w_ + 1e-6), \
            "%s (got %.4f want %.4f)", desc, v_, w_); } while (0)

static NSString *const kSRT =
  @"1\r\n"
   "00:00:01,500 --> 00:00:03,000\r\n"
   "Hello there\r\n"
   "\r\n"
   "2\r\n"
   "00:01:02,250 --> 00:01:04,000\r\n"
   "Two lines\r\n"
   "of text\r\n"
   "\r\n";

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- reading --- */
  NSArray<VESubtitle *> *read = [VESubtitleFile subtitlesFromSRTString: kSRT];
  PASS([read count] == 2, "both entries are read (%lu)",
       (unsigned long)[read count]);
  VESubtitle *first = [read firstObject];
  PASS_NEAR(first.startTime, 1.5, "the start is read");
  PASS_NEAR(first.endTime, 3.0, "and the end");
  PASS_EQUAL(first.text, @"Hello there", "and the words");
  VESubtitle *second = [read lastObject];
  PASS_NEAR(second.startTime, 62.25, "minutes count too");
  PASS_EQUAL(second.text, @"Two lines\nof text",
             "an entry can have more than one line");

  /* Nonsense is refused rather than half read. */
  PASS([[VESubtitleFile subtitlesFromSRTString: @"this is not a subtitle"]
         count] == 0, "something that is not an SRT file gives nothing");

  /* --- writing --- */
  NSString *written = [VESubtitleFile srtStringFromSubtitles: read];
  NSArray<VESubtitle *> *again =
    [VESubtitleFile subtitlesFromSRTString: written];
  PASS([again count] == 2, "what was written can be read again");
  PASS_NEAR([[again lastObject] endTime], 64.0,
            "with the times it had");
  PASS_EQUAL([[again lastObject] text], @"Two lines\nof text",
             "and the words it had");

  /* --- in the project --- */
  VEProject *project = [VEProject new];
  PASS([project.subtitles count] == 0, "a new project has no subtitles");
  for (VESubtitle *subtitle in read)
    [project addSubtitle: subtitle];
  PASS([project.subtitles count] == 2, "they can be put into the project");

  VESubtitle *late = [VESubtitle subtitleWithStart: 0.5
                                                end: 1.0
                                               text: @"First of all"];
  [project addSubtitle: late];
  PASS_NEAR([[project.subtitles firstObject] startTime], 0.5,
            "and are kept in the order they are shown in");
  [late release];

  NSDictionary *plist = [project plistRepresentation];
  VEProject *back = [VEProject projectWithPlist: plist];
  PASS([back.subtitles count] == 3, "subtitles survive saving the project");
  PASS_EQUAL([[back.subtitles firstObject] text], @"First of all",
             "with their words");

  VEProject *copy = [project copy];
  PASS_EQUAL([copy plistRepresentation], plist,
             "a copy of the project has them as well");
  PASS(copy.subtitles[0] != project.subtitles[0], "as copies of their own");
  [copy release];

  [project removeSubtitleWithID: [[project.subtitles firstObject] uniqueID]];
  PASS([project.subtitles count] == 2, "and one can be taken out again");

  /* A project file from before subtitles existed still opens. */
  NSMutableDictionary *old = [NSMutableDictionary dictionaryWithDictionary: plist];
  [old removeObjectForKey: @"subtitles"];
  old[@"project-version"] = @1;
  VEProject *older = [VEProject projectWithPlist: old];
  PASS(older != nil && [older.subtitles count] == 0,
       "a project from before subtitles opens without any");

  [older release];
  [back release];
  [project release];
  [arp release];
  return 0;
}
