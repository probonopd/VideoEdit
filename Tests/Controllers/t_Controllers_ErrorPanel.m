/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Errors are shown in plain words, with what the machine said kept
 * behind a Details button for whoever needs it (SPEC 38). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VEErrorPanel.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEErrorPanel *panel =
    [[VEErrorPanel alloc] initWithMessage: @"The video could not be opened."
                              explanation: @"The file may be damaged or in "
                                            "an unsupported format."
                                   detail: @"avformat_open_input() failed"];
  PASS([panel detailsVisible] == NO, "the technical detail is out of the way");
  PASS([[panel window] isVisible] == NO, "and the panel is not up yet");

  [panel toggleDetails: nil];
  PASS([panel detailsVisible] == YES, "Details brings it out");
  PASS([[panel detailText] rangeOfString: @"avformat_open_input"].location
         != NSNotFound,
       "and it says what the machine said (%s)",
       [[panel detailText] UTF8String]);
  CGFloat expanded = NSHeight([[panel window] frame]);
  [panel toggleDetails: nil];
  PASS([panel detailsVisible] == NO, "and puts it away again");
  PASS(NSHeight([[panel window] frame]) < expanded,
       "the panel is smaller without it");
  [panel release];

  /* An error carries the words for all three parts. */
  NSError *underlying =
    [NSError errorWithDomain: @"MLT" code: 7
                    userInfo: @{ NSLocalizedDescriptionKey:
                                   @"producer could not be created" }];
  NSError *error =
    [NSError errorWithDomain: @"VEMediaEngineErrorDomain" code: 2
                    userInfo: @{
      NSLocalizedDescriptionKey: @"The film could not be rendered.",
      NSLocalizedRecoverySuggestionErrorKey:
        @"The media may have moved since the project was saved.",
      NSUnderlyingErrorKey: underlying }];

  VEErrorPanel *fromError = [[VEErrorPanel alloc] initWithError: error];
  PASS_EQUAL([fromError messageText], @"The film could not be rendered.",
             "the message is what the error says");
  PASS_EQUAL([fromError explanationText],
             @"The media may have moved since the project was saved.",
             "the explanation is the recovery suggestion");
  PASS([[fromError detailText] rangeOfString: @"producer could not be created"]
         .location != NSNotFound,
       "and the detail carries what went wrong underneath");
  [fromError release];

  /* Without any technical detail there is nothing to expand. */
  VEErrorPanel *plain =
    [[VEErrorPanel alloc] initWithMessage: @"Nothing to export."
                              explanation: @"The film is empty."
                                   detail: nil];
  PASS([plain canShowDetails] == NO,
       "a panel without detail offers no Details button");
  [plain release];

  /* Exactly what a failed import builds, which crashed once. */
  {
    NSString *detail = [@[ @"/tmp/a.mp4: The media could not be opened.",
                           @"/tmp/b.mov: The media could not be opened." ]
                          componentsJoinedByString: @"\n"];
    VEErrorPanel *importPanel =
      [[VEErrorPanel alloc]
          initWithMessage: @"2 files could not be imported."
              explanation: @"They may be damaged or in a format "
                            "VideoEdit cannot read."
                   detail: detail];
    PASS(importPanel != nil && [importPanel canShowDetails],
         "the panel a failed import builds comes up");
    [importPanel release];

    VEErrorPanel *empty =
      [[VEErrorPanel alloc] initWithMessage: @"Something went wrong."
                                explanation: nil
                                     detail: nil];
    PASS(empty != nil, "and one without explanation or detail");

    /* A long file name and a list stay inside the panel, line by line. */
    NSString *name = [@"" stringByPaddingToLength: 140
                                       withString: @"Holiday_with_mum_"
                                  startingAtIndex: 0];
    VEErrorPanel *list = [[[VEErrorPanel alloc]
      initWithMessage: [name stringByAppendingString: @" could not be read."]
          explanation: [name stringByAppendingString:
                         @": empty\nshort.mp4: empty\nAll others are there."]
               detail: nil] autorelease];
    NSView *content = [[list window] contentView];
    BOOL inside = YES, listed = NO;
    for (NSView *view in [content subviews])
      {
        if (NSMaxX([view frame]) > NSWidth([content bounds])
            || NSMinY([view frame]) < 0.0
            || NSMaxY([view frame]) > NSHeight([content bounds]))
          inside = NO;
        if ([view isKindOfClass: [NSTextField class]]
            && [[(NSTextField *)view stringValue]
                 hasSuffix: @"\nshort.mp4: empty\nAll others are there."])
          listed = YES;
      }
    PASS(inside, "long names are broken rather than cut off");
    PASS(listed, "and every file of a list has a line of its own");
    [empty release];
  }

  [arp release];
  return 0;
}
