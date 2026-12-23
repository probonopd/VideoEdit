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
