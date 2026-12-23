/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What an assistant does with files: media into the library, and the film
 * into a new file. */

#import "Testing.h"
#import "VEAgentTestClient.h"
#import "../Engine/VETestFixtures.h"

#import <AppKit/AppKit.h>

#import "VEAgentController.h"
#import "VEAgentJobs.h"
#import "VEAgentSupport.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEDocumentController.h"
#import "VEMediaAsset.h"
#import "VEPreferences.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "TimelineController.h"
#import "VideoDocument.h"

#include <sys/stat.h>
#include <unistd.h>

static NSString *base;
static VEAgentController *agent;
static NSInteger lastError;
static NSString *lastMessage;

static id
Call (NSString *method, NSDictionary *params)
{
  NSError *error = nil;
  id answer = [agent callMethod: method params: params error: &error];
  lastError = answer == nil ? [error code] : 0;
  [lastMessage release];
  lastMessage = [[error localizedDescription] retain];
  return answer;
}

static BOOL
Has (NSString *text, NSString *part)
{
  return text != nil && [text rangeOfString: part].location != NSNotFound;
}

/* Lets the application go on until the job is over. */
static NSDictionary *
Wait (NSDictionary *job)
{
  NSDictionary *answer = job;
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 60.0];
  while (([answer[@"state"] isEqual: @"running"]
          || [answer[@"state"] isEqual: @"cancelling"])
         && [limit timeIntervalSinceNow] > 0)
    {
      VETestRun (0.05);
      answer = Call (@"job", @{ @"job": job[@"job"] });
    }
  return answer;
}

static VideoDocument *
NewFilm (void)
{
  NSString *name = Call (@"newDocument",
    @{ @"width": @320, @"height": @180, @"fps": @25 })[@"document"];
  for (VideoDocument *film in
         [[NSDocumentController sharedDocumentController] documents])
    if ([film.identifier isEqual: name])
      {
        film.recoveryStore = [[[VERecoveryStore alloc] initWithDirectory:
          [base stringByAppendingPathComponent: @"Recovery"]] autorelease];
        return film;
      }
  return nil;
}

static id
Import (VideoDocument *film, NSArray *paths)
{
  return Call (@"importMedia",
               @{ @"document": film.identifier, @"paths": paths });
}

static void
TestImport (VideoDocument *film)
{
  NSString *broken = [base stringByAppendingPathComponent: @"broken.mp4"];
  [@"not a film" writeToFile: broken atomically: YES
                    encoding: NSUTF8StringEncoding error: NULL];

  NSDictionary *job = Import (film, @[ VETestRedMP4 (), broken,
                                       VETestWAV (), VETestRedMP4 () ]);
  PASS (job[@"job"] != nil && [film.project.assets count] == 0,
        "an import is a job");
  NSDictionary *end = Wait (job);
  NSDictionary *result = end[@"result"];
  PASS ([end[@"state"] isEqual: @"done"]
          && [result[@"imported"] count] == 2
          && [film.project.assets count] == 2, "both files are in the library");
  PASS_EQUAL ([result[@"imported"] valueForKey: @"id"],
              [film.project.assets valueForKey: @"uniqueID"],
              "the answer has their ids");
  PASS ([result[@"failed"] count] == 1
          && [result[@"failed"][0][@"path"] isEqual: broken]
          && [result[@"failed"][0][@"reason"] length] > 0,
        "and says which one could not be read, and why");
  PASS ([result[@"revision"] unsignedIntegerValue] == film.revision
          && [film isDocumentEdited], "the film has a new revision");
  PASS ([NSApp modalWindow] == nil, "no dialog came up for it");

  end = Wait (Import (film, @[ VETestWAV () ]));
  PASS ([end[@"result"][@"alreadyThere"] count] == 1
          && [film.project.assets count] == 2,
        "a file is not taken in twice, the answer has the id it has");

  Call (@"undo", @{ @"document": film.identifier });
  PASS ([film.project.assets count] == 0, "one undo takes the import back");
  [film.commandStack redo];
}

static void
TestRefusedImports (VideoDocument *film)
{
  NSString *text = [base stringByAppendingPathComponent: @"notes.txt"];
  [@"secret" writeToFile: text atomically: YES
                encoding: NSUTF8StringEncoding error: NULL];
  NSString *pipe = [base stringByAppendingPathComponent: @"pipe.mp4"];
  mkfifo ([pipe fileSystemRepresentation], 0600);
  for (NSString *path in @[ @"red.mp4", @"http://example.com/red.mp4", text,
                            pipe, base,
                            [base stringByAppendingPathComponent: @"no.mp4"] ])
    {
      Import (film, @[ path ]);
      PASS (lastError != 0 && Has (lastMessage, path), "refused: %s",
            [lastMessage UTF8String]);
    }
  Import (film, @[ @4 ]);
  PASS (lastError == VEAgentErrorParameters, "a number is no path");
  Import (film, @[]);
  PASS (lastError == VEAgentErrorParameters, "an empty list is refused");
}

static void
TestImportAndTheUser (VideoDocument *film)
{
  NSUInteger count = [film.project.assets count];
  NSDictionary *job = Import (film, @[ VETestBlueMP4 (), VETestToneMP4 () ]);
  Call (@"cancelJob", @{ @"job": job[@"job"] });
  PASS ([Wait (job)[@"state"] isEqual: @"cancelled"]
          && [film.project.assets count] == count,
        "a cancelled import changes nothing");

  VETimelineView *view = [film.timelineController timelineView];
  job = Import (film, @[ VETestBlueMP4 () ]);
  [view setValue: @1 forKey: @"dragMode"];
  VETestRun (3.0);
  PASS ([Call (@"job", @{ @"job": job[@"job"] })[@"state"]
          isEqual: @"running"] && [film.project.assets count] == count,
        "an import that is ready waits while the user drags something");
  [view setValue: @0 forKey: @"dragMode"];
  PASS ([Wait (job)[@"state"] isEqual: @"done"]
          && [film.project.assets count] == count + 1, "and then comes in");

  VideoDocument *other = NewFilm ();
  job = Import (other, @[ VETestToneMP4 () ]);
  [other close];
  NSDictionary *end = Wait (job);
  PASS ([end[@"state"] isEqual: @"failed"] && end[@"error"] != nil,
        "the film was closed meanwhile (%s)",
        [[end[@"error"] description] UTF8String]);
}

int
main (void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  base = [[NSTemporaryDirectory () stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-files-%d", (int) getpid ()]] retain];
  mkdir ([base fileSystemRepresentation], 0700);
  setenv ("VIDEOEDIT_AGENT_SOCKET", [[base stringByAppendingPathComponent:
    @"agent.sock"] fileSystemRepresentation], 1);

  [VEDocumentController sharedDocumentController];
  [NSApplication sharedApplication];
  [NSApp finishLaunching];
  [[VEPreferences sharedPreferences] resetToDefaults];
  agent = [VEAgentController sharedController];
  for (NSDocument *document in [NSArray arrayWithArray:
         [[NSDocumentController sharedDocumentController] documents]])
    [document close];

  VideoDocument *film = NewFilm ();
  TestImport (film);
  TestRefusedImports (film);
  TestImportAndTheUser (film);

  [film close];
  VETestRun (0.1);
  [[VEPreferences sharedPreferences] resetToDefaults];
  VETestCleanupFixtures ();
  [[NSFileManager defaultManager] removeItemAtPath: base error: NULL];
  [arp release];
  return 0;
}
