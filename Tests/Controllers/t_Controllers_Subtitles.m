/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Subtitles come from and go back to SRT files, and taking them in is an
 * edit like any other: undoable and worth saving. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "VEProject.h"
#import "VESubtitle.h"
#import "VESubtitleFile.h"
#import "VECommandStack.h"
#import "VERecoveryStore.h"
#include <unistd.h>

static NSString *TemporaryPath(NSString *name)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-subs-%d-%@", (int)getpid(), name]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    TemporaryPath(@"recovery")];
  document.recoveryStore = store;
  [store release];

  NSString *srt = TemporaryPath(@"film.srt");
  [@"1\n00:00:01,000 --> 00:00:02,000\nFirst\n\n"
    "2\n00:00:03,000 --> 00:00:04,000\nSecond\n\n"
    writeToFile: srt atomically: YES
       encoding: NSUTF8StringEncoding error: NULL];

  NSError *error = nil;
  PASS([document importSubtitlesFromURL: [NSURL fileURLWithPath: srt]
                                  error: &error],
       "an SRT file is taken in (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  PASS([document.project.subtitles count] == 2,
       "with every line in it (%lu)",
       (unsigned long)[document.project.subtitles count]);
  PASS([document isDocumentEdited], "which counts as a change");

  [document.commandStack undo];
  PASS([document.project.subtitles count] == 0,
       "and taking them in can be undone");
  [document.commandStack redo];
  PASS([document.project.subtitles count] == 2, "and done again");

  /* Back out to a file, and what comes back is the same. */
  NSString *written = TemporaryPath(@"written.srt");
  PASS([document exportSubtitlesToURL: [NSURL fileURLWithPath: written]
                                error: &error],
       "the subtitles are written back out (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  NSArray<VESubtitle *> *again =
    [VESubtitleFile subtitlesFromURL: [NSURL fileURLWithPath: written]
                               error: NULL];
  PASS([again count] == 2
       && [[[again lastObject] text] isEqualToString: @"Second"],
       "with what the project holds");

  /* A file that is not an SRT is refused rather than emptying the film. */
  NSString *nonsense = TemporaryPath(@"nonsense.srt");
  [@"not a subtitle file at all" writeToFile: nonsense atomically: YES
                                    encoding: NSUTF8StringEncoding
                                       error: NULL];
  error = nil;
  PASS(![document importSubtitlesFromURL: [NSURL fileURLWithPath: nonsense]
                                   error: &error]
       && error != nil,
       "a file with no subtitles in it is refused");
  PASS([document.project.subtitles count] == 2,
       "and the subtitles that were there are untouched");

  [document close];
  [document release];
  for (NSString *path in @[ srt, written, nonsense, TemporaryPath(@"recovery") ])
    [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  [arp release];
  return 0;
}
