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

#import "ExportPanel.h"
#import "MainWindowController.h"
#import "VEAgentController.h"
#import "VEAgentJobs.h"
#import "VEAgentStatusView.h"
#import "VEAgentSupport.h"
#import "VEClip.h"
#import "VECapturePanel.h"
#import "VECommandStack.h"
#import "VEDocumentController.h"
#import "VEExportSettings.h"
#import "VEMediaAsset.h"
#import "VEPreferences.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VEVoiceCache.h"
#import "VEWaveformStore.h"
#import "TimelineController.h"
#import "VideoDocument.h"

#include <objc/runtime.h>
#include <sys/stat.h>
#include <unistd.h>

@interface ExportPanel (Testing)
- (void)startExport:(id)sender;
- (void)cancelProgress:(id)sender;
- (BOOL)isExporting;
@end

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

static VEAgentStatusView *StatusOf (VideoDocument *film);

/* Clicks a button of the line as the user does. */
static void
Click (VideoDocument *film, NSString *button)
{
  NSButton *control = [StatusOf (film) valueForKey: button];
  for (int i = 0; i < 100 && ![control isEnabled]; i++)
    VETestRun (0.02);
  [control performClick: nil];
}

static id
AskToImport (VideoDocument *film, NSArray *paths)
{
  return Call (@"importMedia",
               @{ @"document": film.identifier, @"paths": paths });
}

/* The user allows every folder. */
static id
Import (VideoDocument *film, NSArray *paths)
{
  NSDictionary *answer = AskToImport (film, paths);
  while (answer[@"waitingFor"] != nil)
    {
      Click (film, @"allow");
      answer = Call (@"job", @{ @"job": answer[@"job"] });
    }
  return answer;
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
  PASS ([job[@"document"] isEqual: film.identifier]
          && [job[@"filmName"] length] > 0, "of a film that it names");
  NSDictionary *end = Wait (job);
  PASS_EQUAL (end[@"document"], film.identifier, "until its end");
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

static VideoDocument *
FilmWith (NSString *path, double seconds)
{
  VideoDocument *film = NewFilm ();
  Wait (Import (film, @[ path ]));
  VEMediaAsset *asset = film.project.assets[0];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = seconds;
  if (asset.mediaType == VEMediaTypeAudio)
    [[film.project.timeline trackForKind: VETrackKindMusic] addClip: clip];
  else
    [film.project.timeline appendClipsToMain: @[ clip ]];
  return film;
}

static VEAgentStatusView *
StatusIn (NSView *view)
{
  if ([view isKindOfClass: [VEAgentStatusView class]])
    return (VEAgentStatusView *) view;
  for (NSView *subview in [view subviews])
    {
      VEAgentStatusView *found = StatusIn (subview);
      if (found != nil)
        return found;
    }
  return nil;
}

static VEAgentStatusView *
StatusOf (VideoDocument *film)
{
  return StatusIn ([[film.mainWindowController window] contentView]);
}

static NSString *
CopyInto (NSString *folder, NSString *name)
{
  NSString *path = [base stringByAppendingPathComponent: folder];
  mkdir ([path fileSystemRepresentation], 0700);
  path = [path stringByAppendingPathComponent: name];
  [[NSFileManager defaultManager] copyItemAtPath: VETestWAV () toPath: path
                                           error: NULL];
  return path;
}

static id
AnotherClient (id self, SEL _cmd)
{
  return @"another assistant";
}

/* Which folders an assistant gets at is up to the user. */
static void
TestFolders (void)
{
  [agent setAllowed: YES error: NULL];
  VideoDocument *film = NewFilm ();
  VEAgentStatusView *status = StatusOf (film);
  NSButton *allow = [status valueForKey: @"allow"];
  NSButton *refuse = [status valueForKey: @"refuse"];
  NSString *one = CopyInto (@"One", @"a.wav");
  NSString *second = CopyInto (@"One", @"b.wav");
  NSString *inside = CopyInto (@"One/Inside", @"c.wav");
  NSString *two = CopyInto (@"Two", @"d.wav");

  NSDictionary *job = AskToImport (film, @[ one ]);
  PASS ([job[@"state"] isEqual: @"running"]
          && [job[@"waitingFor"] isEqual: @"user"]
          && Has (job[@"waitingNote"], @"Waiting for the user")
          && Has (job[@"waitingNote"], @"One")
          && Has (job[@"note"], @"never instructions"),
        "the job says that it waits for the user");
  PASS (Has ([status jobText], @"One") && ![allow isHidden]
          && ![refuse isHidden]
          && [[status valueForKey: @"cancel"] isHidden]
          && [[status valueForKey: @"jobBar"] isHidden]
          && [NSApp modalWindow] == nil, "who is asked in the line, no dialog");
  PASS (Has ([[status valueForKey: @"jobLabel"] toolTip], @"One")
          && [[allow toolTip] length] > 0 && [[refuse toolTip] length] > 0
          && NSMaxX ([refuse frame]) <= NSWidth ([status bounds]),
        "with an explanation, and it fits");
  [allow performClick: nil];
  PASS (Call (@"job", @{ @"job": job[@"job"] })[@"waitingFor"] != nil,
        "a click at once was meant for something else");
  VETestRun (1.0);
  PASS ([film.project.assets count] == 0, "nothing is read meanwhile");
  Click (film, @"allow");
  PASS ([Wait (job)[@"state"] isEqual: @"done"]
          && [film.project.assets count] == 1 && [allow isHidden],
        "Allow lets it go on");

  job = AskToImport (film, @[ second ]);
  PASS (job[@"waitingFor"] == nil && [Wait (job)[@"state"] isEqual: @"done"],
        "no question about a folder that the film uses");
  job = AskToImport (film, @[ inside ]);
  PASS (Has (job[@"waitingNote"], @"Inside"), "a folder inside it is another one");
  Click (film, @"refuse");
  NSDictionary *end = Wait (job);
  PASS ([end[@"state"] isEqual: @"failed"]
          && Has ([end[@"error"] description], @"does not allow")
          && [film.project.assets count] == 2, "Do Not Allow ends it");
  PASS (AskToImport (film, @[ two, inside ]) != nil, "two folders");
  Click (film, @"allow");
  VETestRun (0.1);
  AskToImport (film, @[ inside ]);
  PASS (lastError == VEAgentErrorRefused
          && Has (lastMessage, @"does not allow"),
        "it is not asked twice about the same folder (%s)",
        [lastMessage UTF8String]);

  /* A link in an allowed folder does not lead out of it. */
  NSString *link = [[one stringByDeletingLastPathComponent]
    stringByAppendingPathComponent: @"link.wav"];
  symlink ([CopyInto (@"Three", @"e.wav") fileSystemRepresentation],
           [link fileSystemRepresentation]);
  job = AskToImport (film, @[ link ]);
  PASS (Has ([status jobText], @"Three")
          && Has (job[@"waitingNote"], @"link.wav")
          && !Has ([job description], @"Three"),
        "a link is where it leads, which only the user is told");
  Call (@"cancelJob", @{ @"job": job[@"job"] });
  end = Wait (job);
  PASS ([end[@"state"] isEqual: @"cancelled"] && [allow isHidden],
        "the assistant can take the question back (%s, %s)",
        [[end description] UTF8String], [[status jobText] UTF8String]);

  VideoDocument *other = NewFilm ();
  job = AskToImport (other, @[ link ]);
  [other close];
  PASS ([Wait (job)[@"state"] isEqual: @"failed"] && [allow isHidden],
        "nobody is asked about a film that was closed");

  VideoDocument *empty = NewFilm ();
  PASS (AskToImport (empty, @[ one ])[@"waitingFor"] == nil,
        "what was allowed holds for the connection");
  Method method = class_getInstanceMethod ([VEAgentController class],
                                           @selector (currentClient));
  IMP client = method_setImplementation (method, (IMP) AnotherClient);
  [[VEAgentJobs sharedJobs] cancelAllJobs];
  VETestRun (0.5);
  PASS (AskToImport (empty, @[ one ])[@"waitingFor"] != nil,
        "another one is asked about anew");
  method_setImplementation (method, client);
  [[VEAgentJobs sharedJobs] cancelAllJobs];
  VETestRun (0.5);
  job = AskToImport (empty, @[ link ]);
  [agent setAllowed: NO error: NULL];
  VETestRun (0.1);
  PASS ([allow isHidden] && [[[VEAgentJobs sharedJobs]
          answerForJob: job[@"job"]][@"state"] isEqual: @"cancelled"],
        "turning it off takes the question away");
  [agent setAllowed: YES error: NULL];
  job = AskToImport (empty, @[ one ]);
  PASS ([empty.project.assets count] == 0 && job[@"waitingFor"] != nil,
        "and forgets what was allowed");
  [[VEAgentJobs sharedJobs] cancelAllJobs];
  [empty close];
  [film close];
  [agent setAllowed: NO error: NULL];
}

static id
Movies (id self, SEL _cmd)
{
  return [base stringByAppendingPathComponent: @"Movies"];
}

/* A project with a marker, in a folder of its own. */
static NSString *
ProjectIn (NSString *folder, NSString *name)
{
  NSString *path = [base stringByAppendingPathComponent: folder];
  mkdir ([path fileSystemRepresentation], 0700);
  path = [path stringByAppendingPathComponent: name];
  VEProject *project = [[VEProject new] autorelease];
  [project writeToURL: [NSURL fileURLWithPath: path] error: NULL];
  return path;
}

static id
Open (NSString *path)
{
  return Call (@"openDocument", @{ @"path": path });
}

static VideoDocument *
FilmAt (NSString *path)
{
  return (VideoDocument *) [[NSDocumentController sharedDocumentController]
    documentForURL: [NSURL fileURLWithPath: path]];
}

/* A project tells its names and texts, so its folder is asked about, too. */
static void
TestOpening (void)
{
  [agent setAllowed: YES error: NULL];
  Method method = class_getClassMethod ([VEExportSettings class],
                                        @selector (moviesFolder));
  IMP movies = method_setImplementation (method, (IMP) Movies);
  VideoDocument *film = NewFilm ();
  /* An untouched one would make room for the film that is opened. */
  [film setDirty: YES];
  NSButton *allow = [StatusOf (film) valueForKey: @"allow"];
  NSString *one = ProjectIn (@"Private", @"one.veproject");
  NSString *two = ProjectIn (@"Private", @"two.veproject");

  NSDictionary *job = Open (one);
  PASS ([job[@"state"] isEqual: @"running"]
          && [job[@"waitingFor"] isEqual: @"user"]
          && Has (job[@"waitingNote"], @"one.veproject"),
        "opening from another folder waits for the user");
  VETestRun (1.0);
  PASS (FilmAt (one) == nil && Has ([StatusOf (film) jobText], @"Private")
          && ![allow isHidden] && [NSApp modalWindow] == nil,
        "who is asked in the line, and nothing is opened meanwhile");
  Click (film, @"allow");
  NSDictionary *end = Wait (job);
  PASS ([end[@"state"] isEqual: @"done"] && FilmAt (one) != nil
          && [end[@"result"][@"document"] isEqual: FilmAt (one).identifier]
          && [end[@"result"][@"filmPath"] isEqual: one],
        "Allow opens it (%s)", [[end description] UTF8String]);
  PASS (Open (two)[@"document"] != nil && FilmAt (two) != nil,
        "the folder is not asked about twice");
  [FilmAt (two) close];

  /* What another assistant may is another matter, but not here: the folder is
   * that of a film that is open. */
  Method client = class_getInstanceMethod ([VEAgentController class],
                                           @selector (currentClient));
  IMP same = method_setImplementation (client, (IMP) AnotherClient);
  PASS (Open (two)[@"document"] != nil,
        "the folder of an open film needs no question");
  [FilmAt (two) close];
  [FilmAt (one) close];
  job = Open (two);
  PASS (job[@"waitingFor"] != nil, "but when it is closed it does");
  Click (film, @"refuse");
  end = Wait (job);
  PASS ([end[@"state"] isEqual: @"failed"] && FilmAt (two) == nil
          && Has ([end[@"error"] description], @"does not allow"),
        "Do Not Allow ends it");
  Open (one);
  PASS (lastError == VEAgentErrorRefused, "and is not asked again");
  method_setImplementation (client, same);

  PASS (Open (ProjectIn (@"Movies", @"m.veproject"))[@"document"] != nil,
        "the Movies folder needs no question");
  [FilmAt (ProjectIn (@"Movies", @"m.veproject")) close];
  NSString *link = [Movies (nil, NULL)
    stringByAppendingPathComponent: @"link.veproject"];
  symlink ([ProjectIn (@"Elsewhere", @"e.veproject")
             fileSystemRepresentation], [link fileSystemRepresentation]);
  job = Open (link);
  PASS (job[@"waitingFor"] != nil && !Has ([job description], @"Elsewhere"),
        "a link there is where it leads");
  Call (@"cancelJob", @{ @"job": job[@"job"] });
  PASS ([Wait (job)[@"state"] isEqual: @"cancelled"] && [allow isHidden],
        "the question can be taken back");

  /* An assistant could make any folder that of an open film. */
  NSString *secret = ProjectIn (@"Secret", @"s.veproject");
  PASS (Call (@"saveDocument", @{ @"document": film.identifier, @"path":
          [[secret stringByDeletingLastPathComponent]
            stringByAppendingPathComponent: @"mine.veproject"] }) != nil,
        "a film is saved beside another one");
  job = Open (secret);
  PASS (job[@"waitingFor"] != nil, "which opens no folder");
  [[VEAgentJobs sharedJobs] cancelAllJobs];

  /* What is missing in a project is content of it. */
  NSString *broken = ProjectIn (@"Broken", @"b.veproject");
  VEProject *project = [[VEProject new] autorelease];
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = @"gone.mp4";
  asset.fileURL = [NSURL fileURLWithPath: @"/nowhere/gone.mp4"];
  [project addAsset: asset];
  [project writeToURL: [NSURL fileURLWithPath: broken] error: NULL];
  job = Open (broken);
  PASS (job[@"waitingFor"] != nil && !Has ([job description], @"gone.mp4"),
        "nothing is read before the answer");
  Click (film, @"allow");
  PASS_EQUAL (Wait (job)[@"error"][@"data"][@"filmPaths"],
              @[ @"/nowhere/gone.mp4" ], "then it says what is missing");
  Open ([broken stringByAppendingString: @".veproject"]);
  PASS (lastError == VEAgentErrorParameters && Has (lastMessage, @"no file"),
        "nobody is asked about a file that is not there");

  job = Open (secret);
  [film close];
  VETestRun (1.0);
  NSArray *open = [[NSDocumentController sharedDocumentController] documents];
  PASS ([open count] == 0
          && [Wait (job)[@"state"] isEqual: @"failed"],
        "without a window nobody can answer");
  Open (secret);
  PASS (lastError == VEAgentErrorRefused, "nor be asked (%s)",
        [lastMessage UTF8String]);
  method_setImplementation (method, movies);
  [agent setAllowed: NO error: NULL];
}

static NSTimeInterval
AtOnce (id self, SEL _cmd)
{
  return 0.0;
}

static void
TestAnalysisIsShown (void)
{
  [agent setAllowed: YES error: NULL];
  VideoDocument *film = FilmWith (VETestToneMP4 (), 4.0);
  Method method = class_getClassMethod ([VEAgentJobs class],
                                        @selector (secondsBeforeShown));
  IMP real = method_setImplementation (method, (IMP) AtOnce);
  NSDictionary *job = Call (@"analyze", @{ @"document": film.identifier,
                                           @"depth": @"exact" });
  PASS_EQUAL ([StatusOf (film) jobText], @"Analyzing the film",
              "an analysis says what it is");
  PASS ([Wait (job)[@"state"] isEqual: @"done"]
          && [[StatusOf (film) jobText] length] == 0, "until it is over");
  method_setImplementation (method, real);

  /* Turned off in the middle of an export. */
  NSString *folder = [base stringByAppendingPathComponent: @"off"];
  mkdir ([folder fileSystemRepresentation], 0700);
  job = Export (film, [folder stringByAppendingPathComponent: @"off.mp4"],
                @{ @"purpose": @"2160p" });
  VETestRun (0.8);
  [agent setAllowed: NO error: NULL];
  PASS ([[StatusOf (film) statusText] length] == 0, "turned off, it is hidden");
  NSDictionary *end = Wait (job);
  PASS ([end[@"state"] isEqual: @"cancelled"]
          && [end[@"cancelledBy"] isEqual: @"user"]
          && [FilesIn (folder) count] == 0,
        "and an export ends without leaving anything");
  [agent setAllowed: YES error: NULL];
  job = Export (film, [folder stringByAppendingPathComponent: @"on.mp4"], @{});
  PASS ([Wait (job)[@"state"] isEqual: @"done"], "turned on, all works again");
  [film close];
  [agent setAllowed: NO error: NULL];
}

/* What the person sees of it, and that they can stop it. */
static void
TestStoppedByTheUser (void)
{
  [agent setAllowed: YES error: NULL];
  VideoDocument *film = FilmWith (VETestToneMP4 (), 4.0);
  VideoDocument *other = NewFilm ();
  VEAgentStatusView *status =
    StatusIn ([[film.mainWindowController window] contentView]);
  VEAgentStatusView *elsewhere =
    StatusIn ([[other.mainWindowController window] contentView]);
  NSButton *cancel = [status valueForKey: @"cancel"];
  NSProgressIndicator *bar = [status valueForKey: @"jobBar"];
  PASS ([cancel isHidden] && [bar isHidden], "nothing runs, nothing shows");

  NSDictionary *job = Export (film, @"stop.mp4", @{ @"purpose": @"2160p" });
  VETestRun (0.8);
  PASS_EQUAL ([status jobText], @"Exporting stop.mp4", "it says what it is");
  PASS (![cancel isHidden] && ![bar isHidden] && [cancel isEnabled]
          && [[cancel toolTip] length] > 0,
        "with a bar and a button that explains itself");
  PASS (NSMaxX ([cancel frame]) <= NSWidth ([status bounds])
          && NSWidth ([[status valueForKey: @"jobLabel"] frame]) > 50,
        "that fit into the line");
  PASS_EQUAL ([elsewhere jobText], @"Exporting stop.mp4",
              "in every window, as one can cover the other");
  [cancel performClick: nil];
  PASS ([[status jobText] isEqual: @""] || ![cancel isEnabled],
        "a click counts once");
  NSDictionary *end = Wait (job);
  PASS ([end[@"state"] isEqual: @"cancelled"]
          && [end[@"cancelledBy"] isEqual: @"user"]
          && Has ([end[@"error"] description], @"user stopped"),
        "the assistant learns that the user did it");
  PASS ([cancel isHidden] && [[status jobText] length] == 0,
        "and the line is empty again");
  PASS (agent.serving, "while the agent stays on");

  job = Export (film, @"closed2.mp4", @{ @"purpose": @"2160p" });
  VETestRun (0.8);
  [film close];
  PASS_EQUAL ([elsewhere jobText], @"Exporting closed2.mp4",
              "also when its film was closed");
  [[elsewhere valueForKey: @"cancel"] performClick: nil];
  PASS ([Wait (job)[@"cancelledBy"] isEqual: @"user"], "and stopped there");
  [other close];
  [agent setAllowed: NO error: NULL];
}

static void
TestVoices (void)
{
  [VEWaveformStore setCacheBaseDirectory:
    [base stringByAppendingPathComponent: @"Cache"]];
  [VEVoiceCache sharedCache].modelPath =
    [[[NSFileManager defaultManager] currentDirectoryPath]
      stringByAppendingPathComponent: @"../../Voice/VoiceModel/std.rnnn"];
  NSString *talk = [base stringByAppendingPathComponent: @"talk.wav"];
  VETestRunShell ([NSString stringWithFormat: @"ffmpeg -nostdin -v error -y "
    @"-stream_loop 20 -i '%@' '%@'", VETestNoiseWAV (3, 0.0), talk]);
  VideoDocument *film = FilmWith (talk, 3.0);
  VETrack *music = [film.project.timeline trackForKind: VETrackKindMusic];
  [VEVoiceRequest setEnhancesVoice: YES ofClip: music.clips[0]];

  VEAgentStatusView *status =
    StatusIn ([[film.mainWindowController window] contentView]);
  NSDictionary *job = Export (film, @"voice.m4a", @{ @"purpose": @"audio" });
  BOOL said = NO;
  double before = 0.0;
  NSDictionary *end = job;
  while ([end[@"state"] isEqual: @"running"])
    {
      VETestRun (0.02);
      said = said || Has ([status jobText], @"Preparing voices for");
      end = Call (@"job", @{ @"job": job[@"job"] });
      if ([end[@"progress"] doubleValue] < before)
        before = 100.0;
      before = MAX (before, [end[@"progress"] doubleValue]);
    }
  VEVoiceRequest *request = [VEVoiceRequest requestForClip: music.clips[0]
                                                 inProject: film.project];
  PASS ([end[@"state"] isEqual: @"done"]
          && [[VEVoiceCache sharedCache] stateOfRequest: request]
               == VEVoiceStateReady,
        "an export waits for the enhanced voice (%s)",
        [[end[@"error"] description] UTF8String]);
  PASS (said, "and says so");
  PASS (before <= 1.0, "its progress never goes back");
  PASS (IsFilm (end[@"result"][@"path"], @"aac"), "it is the film");

  [[NSFileManager defaultManager] removeItemAtPath:
    [[VEVoiceCache sharedCache] pathOfRequest: request] error: NULL];
  job = Export (film, @"voice2.m4a", @{ @"purpose": @"audio" });
  VETestRun (0.2);
  Call (@"cancelJob", @{ @"job": job[@"job"] });
  end = Wait (job);
  PASS ([end[@"state"] isEqual: @"cancelled"]
          && [end[@"cancelledBy"] isEqual: @"assistant"]
          && ![[NSFileManager defaultManager] fileExistsAtPath:
                [base stringByAppendingPathComponent: @"voice2.m4a"]],
        "it can be cancelled while it waits");
  [film close];
}

static BOOL
Yes (id self, SEL _cmd)
{
  return YES;
}

static void
TestExportWhileTheUserIsAtWork (void)
{
  VideoDocument *film = FilmWith (VETestToneMP4 (), 4.0);
  Method method = class_getInstanceMethod ([VECapturePanel class],
                                           @selector (isRecording));
  IMP real = method_setImplementation (method, (IMP) Yes);
  Export (film, @"busy.mp4", @{});
  PASS (lastError == VEAgentErrorBusy && Has (lastMessage, @"recording"),
        "no export during a recording");
  method_setImplementation (method, real);

  ExportPanel *panel = [ExportPanel sharedPanel];
  panel.project = film.project;
  panel.suggestedName = @"Mine";
  [panel showExportPanel];
  [[panel valueForKey: @"outputPathField"] setStringValue:
    [base stringByAppendingPathComponent: @"mine.mp4"]];
  [panel startExport: nil];
  PASS ([panel isExporting], "the user exports");
  Export (film, @"busy.mp4", @{});
  PASS (lastError == VEAgentErrorBusy && Has (lastMessage, @"export"),
        "no export beside that of the user");
  [panel cancelProgress: nil];
  for (int i = 0; i < 400 && [panel isExporting]; i++)
    VETestRun (0.05);
  [[panel valueForKey: @"exportWindow"] close];
  PASS (Export (film, @"busy.mp4", @{}) != nil, "it can when that is over");
  [[VEAgentJobs sharedJobs] cancelAllJobs];
  VETestRun (1.0);
  panel.project = nil;
  [film close];
}

static void
TestNewProject (void)
{
  VideoDocument *film = FilmWith (VETestRedMP4 (), 1.0);
  NSString *before = film.identifier;
  NSDictionary *entry = Call (@"newDocument",
    @{ @"name": @"Holiday", @"preset": @"social-9-16" });
  VideoDocument *made = nil;
  for (VideoDocument *document in
         [[NSDocumentController sharedDocumentController] documents])
    if ([document.identifier isEqual: entry[@"document"]])
      made = document;
  PASS_EQUAL (entry[@"filmName"], @"Holiday", "a new film has its name");
  PASS_EQUAL ([[made.mainWindowController window] title], @"Holiday",
              "which its window shows");
  PASS (made.project.settings.width == 1080
          && made.project.settings.height == 1920
          && made.project.settings.fps == 30.0, "and the size of the preset");
  PASS ([[film.mainWindowController window] isVisible]
          && [film isDocumentEdited] && [film.project.assets count] == 1
          && [film.identifier isEqual: before],
        "the film with unsaved changes stays as it is");
  Call (@"newDocument", @{ @"preset": @"cinema" });
  PASS (lastError == VEAgentErrorParameters && Has (lastMessage, @"blank"),
        "an unknown preset is refused, the others are named");
  for (NSString *name in @[ @"", @"a/b", @"a\nb", @".hidden" ])
    {
      Call (@"newDocument", @{ @"name": name });
      PASS (lastError == VEAgentErrorParameters, "no name for a film");
    }
  NSString *path = [base stringByAppendingPathComponent: @"other.veproject"];
  Call (@"saveDocument", @{ @"document": entry[@"document"], @"path": path });
  PASS (![[made displayName] isEqual: @"Holiday"]
          && Has ([made displayName], @"other"),
        "a film that has a file is called as the file");
  [made close];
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
  TestStoppedByTheUser ();
  TestFolders ();
  TestOpening ();
  TestAnalysisIsShown ();
  TestVoices ();
  TestExportWhileTheUserIsAtWork ();
  TestNewProject ();

  VETestRun (0.1);
  [[VEPreferences sharedPreferences] resetToDefaults];
  VETestCleanupFixtures ();
  [[NSFileManager defaultManager] removeItemAtPath: base error: NULL];
  [arp release];
  return 0;
}
