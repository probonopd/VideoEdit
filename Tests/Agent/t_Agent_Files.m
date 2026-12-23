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

static id
Export (VideoDocument *film, NSString *name, NSDictionary *more)
{
  NSMutableDictionary *params =
    [NSMutableDictionary dictionaryWithDictionary: more];
  params[@"document"] = film.identifier;
  params[@"path"] = [name isAbsolutePath] ? name
    : [base stringByAppendingPathComponent: name];
  return Call (@"exportFilm", params);
}

/* The names in the folder, without those of the fixtures. */
static NSArray *
FilesIn (NSString *folder)
{
  return [[[NSFileManager defaultManager] contentsOfDirectoryAtPath: folder
    error: NULL] sortedArrayUsingSelector: @selector (compare:)];
}

static void
TestRefusedExports (VideoDocument *film)
{
  Export (film, @"film.mp4", @{});
  PASS (lastError == VEAgentErrorRefused && Has (lastMessage, @"empty"),
        "an empty film is not exported (%s)", [lastMessage UTF8String]);

  VEMediaAsset *asset = film.project.assets[0];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = 2.0;
  [film.project.timeline appendClipsToMain: @[ clip ]];

  NSString *there = [base stringByAppendingPathComponent: @"there.mp4"];
  [@"a film of the user" writeToFile: there atomically: YES
                            encoding: NSUTF8StringEncoding error: NULL];
  symlink ("/nowhere/at/all",
           [[base stringByAppendingPathComponent: @"link.mp4"]
             fileSystemRepresentation]);
  for (NSString *path in @[ there, @"link.mp4", @"film.sh", @"film.m4a",
                            @"folder/film.mp4" ])
    {
      Export (film, path, @{});
      PASS (lastError == VEAgentErrorRefused, "refused: %s",
            [lastMessage UTF8String]);
    }
  PASS (![[NSFileManager defaultManager] fileExistsAtPath:
           [base stringByAppendingPathComponent: @"folder"]],
        "no folder is made");
  Call (@"exportFilm", @{ @"document": film.identifier, @"path": @"a.mp4" });
  PASS (lastError == VEAgentErrorRefused, "a relative path is refused");
  Export (film, @"film.mp4", @{ @"purpose": @"cinema" });
  PASS (lastError == VEAgentErrorParameters && Has (lastMessage, @"vertical"),
        "an unknown purpose is refused, the known ones are named");
  Export (film, @"film.png", @{ @"purpose": @"picture" });
  PASS (lastError == VEAgentErrorParameters, "a picture needs a time");
  Export (film, @"film.png", @{ @"purpose": @"picture", @"time": @2 });
  PASS (lastError == VEAgentErrorParameters, "a time inside the film");
  Export (film, @"film.mp4", @{ @"revision": @(film.revision + 1) });
  PASS (lastError == VEAgentErrorFilmChanged,
        "a film that has changed is not exported");
}

static BOOL
IsFilm (NSString *path, NSString *wanted)
{
  return VETestRunShell ([NSString stringWithFormat:
    @"test \"$(ffprobe -v error -show_entries stream=codec_name,width "
    @"-of csv=p=0 '%@' | tr '\\n' ' ')\" = '%@ '", path, wanted]);
}

static void
TestExport (VideoDocument *film)
{
  NSString *path = [base stringByAppendingPathComponent: @"film.mp4"];
  NSDictionary *job = Export (film, path, @{ @"purpose": @"best" });
  PASS ([job[@"state"] isEqual: @"running"], "an export is a job");
  Export (film, @"second.mp4", @{});
  PASS (lastError == VEAgentErrorBusy, "there is one at a time");
  NSDictionary *end = Wait (job);
  NSDictionary *result = end[@"result"];
  PASS ([end[@"state"] isEqual: @"done"]
          && [result[@"path"] isEqual: path]
          && [result[@"bytes"] intValue] > 1000
          && [result[@"length"] doubleValue] == 2.0
          && [result[@"width"] intValue] == 320, "it ends with what it wrote");
  PASS (IsFilm (path, @"h264,320 aac"), "which is the film");
  PASS ([result[@"revision"] unsignedIntegerValue] == film.revision,
        "and names the revision of the film that is in it");

  path = [base stringByAppendingPathComponent: @"film.m4a"];
  end = Wait (Export (film, path, @{ @"purpose": @"audio" }));
  PASS ([end[@"state"] isEqual: @"done"] && IsFilm (path, @"aac"),
        "only the sound (%s)", [[end[@"error"] description] UTF8String]);
  path = [base stringByAppendingPathComponent: @"film.png"];
  end = Wait (Export (film, path, @{ @"purpose": @"picture", @"time": @1 }));
  PASS ([end[@"state"] isEqual: @"done"] && IsFilm (path, @"png,320"),
        "or one picture (%s)", [[end[@"error"] description] UTF8String]);
}

static void
TestExportAndTheUser (VideoDocument *film)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *folder = [base stringByAppendingPathComponent: @"out"];
  mkdir ([folder fileSystemRepresentation], 0700);
  NSString *path = [folder stringByAppendingPathComponent: @"film.mp4"];

  NSDictionary *job = Export (film, path, @{ @"purpose": @"2160p" });
  VETestRun (0.5);
  Call (@"cancelJob", @{ @"job": job[@"job"] });
  PASS ([Wait (job)[@"state"] isEqual: @"cancelled"]
          && [FilesIn (folder) count] == 0,
        "a cancelled export leaves nothing");

  /* Somebody else takes the name while the film is rendered. */
  job = Export (film, path, @{});
  VETestRun (0.1);
  [@"a film of the user" writeToFile: path atomically: YES
                            encoding: NSUTF8StringEncoding error: NULL];
  NSDictionary *end = Wait (job);
  PASS ([end[@"state"] isEqual: @"failed"],
        "a name that is taken meanwhile is a failure (%s)",
        [[end[@"error"] description] UTF8String]);
  PASS_EQUAL ([NSString stringWithContentsOfFile: path
                 encoding: NSUTF8StringEncoding error: NULL],
              @"a film of the user", "the file that is there stays");
  PASS ([FilesIn (folder) count] == 1, "with nothing beside it");

  path = [folder stringByAppendingPathComponent: @"closed.mp4"];
  job = Export (film, path, @{});
  [film close];
  end = Wait (job);
  PASS ([end[@"state"] isEqual: @"done"] && [fm fileExistsAtPath: path],
        "an export goes on when the user closes the film");

  film = NewFilm ();
  [agent setAllowed: YES error: NULL];
  Wait (Import (film, @[ VETestRedMP4 () ]));
  VEMediaAsset *asset = film.project.assets[0];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = 2.0;
  [film.project.timeline appendClipsToMain: @[ clip ]];
  path = [folder stringByAppendingPathComponent: @"off.mp4"];
  job = Export (film, path, @{ @"purpose": @"2160p" });
  VETestRun (0.3);
  [agent setAllowed: NO error: NULL];
  PASS ([Wait (job)[@"state"] isEqual: @"cancelled"]
          && ![fm fileExistsAtPath: path],
        "turning the agent off stops its export");
  [film close];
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
  TestRefusedExports (film);
  TestExport (film);
  TestExportAndTheUser (film);

  VETestRun (0.1);
  [[VEPreferences sharedPreferences] resetToDefaults];
  VETestCleanupFixtures ();
  [[NSFileManager defaultManager] removeItemAtPath: base error: NULL];
  [arp release];
  return 0;
}
