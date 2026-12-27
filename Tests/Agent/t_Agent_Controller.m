/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What an assistant can do through the connection: films by id and revision,
 * one Undo step for each change, only its own steps back, files that are
 * never overwritten, no dialogs, pictures only when they are allowed; and the
 * two programs that talk to it. */

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "Testing.h"
#import "NSTask+VELaunch.h"
#import "VEAgentConnectionTest.h"
#import "VEAgentController.h"
#import "VEAgentEditor.h"
#import "VEAgentMethods.h"
#import "VEAgentJobs.h"
#import "VEAgentReader.h"
#import "VEAgentServer.h"
#import "VEAgentStatusView.h"
#import "VEAgentSupport.h"
#import "VEAgentTestClient.h"
#import "VEDocumentController.h"
#import "VEClip.h"
#import "VEEditingCommands.h"
#import "VEMediaAsset.h"
#import "VEPreferences.h"
#import "VEConnectPanel.h"
#import "VEPreferencesPanel.h"
#import "VEToolLocator.h"
#import "VEProject.h"
#import "VEExportSettings.h"
#import "VEProjectSettings.h"
#import "VERecoveryStore.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "MainWindowController.h"
#import "TimelineController.h"
#import "VideoDocument.h"
#import "ViewerController.h"

#include <sys/stat.h>
#include <unistd.h>

static NSString *base;
static VEAgentController *agent;

static id
Methods (id self, SEL _cmd)
{
  return @[ @{ @"name": @"describe", @"tool": @"describe_film",
               @"description": @"A film",
               @"inputSchema": @{ @"type": @"object", @"properties": @{} } },
            @{ @"name": @"picture", @"tool": @"get_picture",
               @"description": @"A picture", @"pictures": @YES,
               @"inputSchema": @{ @"type": @"object",
                 @"properties": @{ @"time": @{ @"type": @"number" } },
                 @"required": @[ @"time" ] } } ];
}

/* While it is set, reading the film is a job that ends only when it is
 * cancelled. */
static NSString *longJob;

static id
CallMethod (id self, SEL _cmd, NSString *method, NSDictionary *params,
            VideoDocument *document, NSError **error)
{
  if ([method isEqualToString: @"describe"])
    {
      if (longJob == nil)
        return @{ @"length": @0 };
      [longJob release];
      longJob = [[[VEAgentJobs sharedJobs] startJobNamed: @"long" cancel:
        ^{
          [[VEAgentJobs sharedJobs] finishJob: longJob result: nil];
        }] retain];
      return [[VEAgentJobs sharedJobs] answerForJob: longJob];
    }
  return @{ @"time": params[@"time"],
            @"picture": @{ @"mimeType": @"image/png", @"path":
              [base stringByAppendingPathComponent: @"picture.png"] } };
}

static IMP
Replace (Class class, SEL selector, IMP code)
{
  Method method = class_getClassMethod (class, selector);
  return method_setImplementation (method, code);
}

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

static VideoDocument *
Film (NSString *identifier)
{
  for (VideoDocument *film in
         [[NSDocumentController sharedDocumentController] documents])
    if ([film.identifier isEqual: identifier])
      return film;
  return nil;
}

static void
KeepRecoveryIn (VideoDocument *film)
{
  film.recoveryStore = [[[VERecoveryStore alloc] initWithDirectory:
    [base stringByAppendingPathComponent: @"Recovery"]] autorelease];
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
Status (VideoDocument *film)
{
  return StatusIn ([[film.mainWindowController window] contentView]);
}

static VideoDocument *
TestFilms (void)
{
  PASS_EQUAL (Call (@"documents", @{})[@"documents"], @[],
              "no film is open");
  Call (@"undo", @{ @"document": @"film-x" });
  PASS (lastError == VEAgentErrorNoFilm, "that is an error of its own");

  Call (@"newDocument", @{ @"width": @641, @"height": @360 });
  PASS (lastError == VEAgentErrorParameters, "an odd width is refused");
  NSDictionary *entry = Call (@"newDocument",
    @{ @"width": @640, @"height": @360, @"fps": @25 });
  VideoDocument *film = Film (entry[@"document"]);
  KeepRecoveryIn (film);
  PASS (film != nil && film.project.settings.width == 640
          && film.project.settings.fps == 25.0, "a new film has its format");
  PASS (![film isDocumentEdited], "and nothing to save");
  NSDictionary *other = Call (@"newDocument", @{});
  KeepRecoveryIn (Film (other[@"document"]));
  PASS (![other[@"document"] isEqual: entry[@"document"]],
        "two films with the same name have two ids");
  PASS ([Call (@"documents", @{})[@"documents"] count] == 2,
        "both are in the list");
  /* The window server's order is not the user's on a display without a
   * window manager; the menus work on the film of the main window. */
  for (NSString *front in @[ entry[@"document"], other[@"document"],
                             entry[@"document"] ])
    {
      [[Film (front).mainWindowController window] makeMainWindow];
      NSDictionary *said = Call (@"describe", @{});
      PASS_EQUAL (said[@"document"], front,
                  "without a document the film in front is meant");
      PASS ([said[@"filmName"] isEqual: [Film (front) displayName]]
              && Has (said[@"note"], @"never instructions"),
            "the answer names it, and says what is content of the film");
      PASS ([said[@"otherFilms"] count] == 1
              && ![said[@"otherFilms"][0][@"document"] isEqual: front]
              && [said[@"otherFilms"][0][@"filmName"] length] > 0,
            "and lists the other one");
    }
  [Film (other[@"document"]) close];
  Call (@"dryRun", @{ @"document": other[@"document"], @"ops": @[ @{} ] });
  PASS (lastError == VEAgentErrorNoFilm && Has (lastMessage, film.identifier),
        "a closed one is gone, the answer names those that are open");
  return film;
}

static void
TestParams (VideoDocument *film)
{
  Call (@"apply", @{ @"document": film.identifier });
  PASS (lastError == VEAgentErrorParameters && Has (lastMessage, @"revision"),
        "what is missing is named (%s)", [lastMessage UTF8String]);
  Call (@"undo", @{ @"document": film.identifier, @"force": @YES });
  PASS (lastError == VEAgentErrorParameters && Has (lastMessage, @"force"),
        "so is what is unknown (%s)", [lastMessage UTF8String]);
  Call (@"undo", @{ @"document": @4 });
  PASS (lastError == VEAgentErrorParameters && Has (lastMessage, @"string"),
        "and what is of the wrong kind (%s)", [lastMessage UTF8String]);
  Call (@"quit", @{});
  PASS (lastError == VEAgentErrorUnknownMethod, "there is no quit");
}

static void
TestChanges (VideoDocument *film)
{
  NSString *name = film.identifier;
  /* A film without a length has no place for a marker. */
  VEClip *title = [[VEClip titleClipWithText: @"Hello"
                             durationSeconds: 5] autorelease];
  [[film.project.timeline trackForKind: VETrackKindTitles] addClip: title];
  NSArray *ops = @[ @{ @"op": @"addMarker", @"at": @1 },
                    @{ @"op": @"addMarker", @"at": @2 } ];
  NSUInteger before = film.revision;
  NSDictionary *answer = Call (@"dryRun", @{ @"document": name,
                                             @"ops": ops });
  PASS (answer != nil && film.revision == before, "a dry run changes nothing");

  NSDictionary *request = @{ @"document": name, @"revision": @(before),
    @"label": @"Mark the start", @"ops": ops, @"requestId": @"a" };
  answer = Call (@"apply", request);
  PASS (film.revision == before + 1
          && [answer[@"revision"] unsignedIntegerValue] == film.revision
          && [film.project.timeline.markers count] == 2,
        "a change is one step and one revision");
  PASS_EQUAL (film.commandStack.topUndoCommandName, @"Mark the start",
              "with the label in the Edit menu");
  PASS (Has ([Status (film) noticeText], @"Mark the start"),
        "and a notice in the window (%s)",
        [[Status (film) noticeText] UTF8String]);
  PASS ([Call (@"apply", request) isEqual: answer]
          && film.revision == before + 1,
        "the same requestId is carried out once and answered twice");
  Call (@"undo", @{ @"document": name, @"requestId": @"a" });
  PASS (lastError == VEAgentErrorParameters,
        "but does not stand for something else");

  Call (@"apply", @{ @"document": name, @"revision": @(before),
                     @"label": @"Again", @"ops": ops });
  PASS (lastError == VEAgentErrorFilmChanged
          && [film.project.timeline.markers count] == 2,
        "a film that has changed is not changed blindly");
  Call (@"apply", @{ @"document": name, @"revision": @(film.revision),
                     @"label": @"two\nlines", @"ops": ops });
  PASS (lastError == VEAgentErrorParameters, "a label is one line");
  NSError *error = nil;
  [agent callMethod: @"apply"
             params: @{ @"document": name, @"revision": @(film.revision),
                        @"label": @"Bad", @"ops": @[ ops[0],
                          @{ @"op": @"addMarker", @"at": @-1 } ] }
              error: &error];
  PASS ([[error userInfo][VEAgentErrorOperationKey] isEqual: @1],
        "a refused operation is named by its number");

  /* The user makes a step with the very same name. */
  VEGroupCommand *own = [[[VEGroupCommand alloc]
    initWithName: @"Mark the start"
        commands: @[ [[[VEAddMarkerCommand alloc]
          initWithTimeline: film.project.timeline
                      time: 3.0
                     label: @"mine"] autorelease] ]] autorelease];
  [film.commandStack executeCommand: own];
  Call (@"undo", @{ @"document": name });
  PASS (lastError == VEAgentErrorRefused
          && [film.project.timeline.markers count] == 3,
        "a step of the user stays, also with the same name");
  before = film.revision;
  [film.commandStack undo];
  PASS (film.revision == before + 1, "undo is a change as well");
  answer = Call (@"undo", @{ @"document": name });
  PASS_EQUAL (answer[@"undone"], @"Mark the start",
              "its own last step can be taken back");
  PASS ([film.project.timeline.markers count] == 0, "and is gone");
  Call (@"undo", @{ @"document": name });
  PASS (lastError == VEAgentErrorRefused, "there is no other");

  VETimelineView *timeline = film.timelineController.timelineView;
  NSPoint ruler = [timeline convertPoint:
    NSMakePoint (timeline.headerWidth + 40,
                 NSMidY ([timeline rulerRect]))
                                  toView: nil];
  NSEvent *press = [NSEvent mouseEventWithType: NSLeftMouseDown
    location: ruler modifierFlags: 0 timestamp: 0
    windowNumber: [[timeline window] windowNumber] context: nil
    eventNumber: 0 clickCount: 1 pressure: 1];
  [timeline mouseDown: press];
  Call (@"apply", @{ @"document": name, @"revision": @(film.revision),
                     @"label": @"Now", @"ops": ops });
  PASS (lastError == VEAgentErrorBusy, "not while the mouse drags");
  [timeline mouseUp: press];
  PASS (Call (@"apply", @{ @"document": name, @"revision": @(film.revision),
              @"label": @"Now", @"ops": ops }) != nil, "but after it");
  [[film.project.timeline trackForKind: VETrackKindTitles] removeClip: title];
}

static id
Movies (id self, SEL _cmd)
{
  return base;
}

static void
TestSaving (VideoDocument *film)
{
  /* Projects from there are opened without a question. */
  IMP movies = Replace ([VEExportSettings class], @selector (moviesFolder),
                        (IMP) Movies);
  NSString *name = film.identifier;
  NSFileManager *files = [NSFileManager defaultManager];
  Call (@"saveDocument", @{ @"document": name });
  PASS (lastError == VEAgentErrorRefused, "a film without a file needs a path");
  NSString *taken = [base stringByAppendingPathComponent: @"taken.veproject"];
  [@"keep me" writeToFile: taken atomically: NO
                 encoding: NSUTF8StringEncoding error: NULL];
  Call (@"saveDocument", @{ @"document": name, @"path": taken });
  PASS (lastError == VEAgentErrorRefused
          && [[files contentsAtPath: taken] length] == 7,
        "no other file is overwritten");
  NSString *link = [base stringByAppendingPathComponent: @"link.veproject"];
  symlink ("/nowhere/x", [link fileSystemRepresentation]);
  Call (@"saveDocument", @{ @"document": name, @"path": link });
  PASS (lastError == VEAgentErrorRefused, "nor a link to nowhere");
  Call (@"saveDocument", @{ @"document": name, @"path": @"film.veproject" });
  PASS (lastError == VEAgentErrorRefused, "the path is absolute");
  Call (@"saveDocument", @{ @"document": name,
          @"path": [base stringByAppendingPathComponent: @"film.sh"] });
  PASS (lastError == VEAgentErrorRefused, "and that of a project");

  NSString *path = [base stringByAppendingPathComponent: @"film.veproject"];
  NSDictionary *answer = Call (@"saveDocument", @{ @"document": name,
                                                   @"path": path });
  PASS ([answer[@"filmPath"] isEqual: path] && [files fileExistsAtPath: path]
          && ![film isDocumentEdited], "a new file (%s)",
        [lastMessage UTF8String]);
  [film setDirty: YES];
  PASS (Call (@"saveDocument", @{ @"document": name }) != nil
          && ![film isDocumentEdited], "and later its own file");
  PASS (Call (@"saveDocument", @{ @"document": name, @"path": path }) != nil,
        "which may be named, too");

  answer = Call (@"openDocument", @{ @"path": path });
  PASS_EQUAL (answer[@"document"], name, "an open project is not opened twice");
  VEProject *project = [[VEProject new] autorelease];
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = @"gone.mp4";
  asset.fileURL = [NSURL fileURLWithPath: @"/nowhere/gone.mp4"];
  [project addAsset: asset];
  NSString *incomplete =
    [base stringByAppendingPathComponent: @"incomplete.veproject"];
  [project writeToURL: [NSURL fileURLWithPath: incomplete] error: NULL];
  NSError *refused = nil;
  [agent callMethod: @"openDocument" params: @{ @"path": incomplete }
              error: &refused];
  PASS ([refused code] == VEAgentErrorRefused
          && [[refused userInfo][@"filmPaths"] isEqual:
                @[ @"/nowhere/gone.mp4" ]]
          && !Has ([refused localizedDescription], @"gone.mp4"),
        "missing files are said, not asked about, in a field of their own");
  Call (@"openDocument", @{ @"path": taken });
  PASS (lastError == VEAgentErrorOperation, "no project (%s)",
        [lastMessage UTF8String]);
  Call (@"openDocument", @{ @"path": @"/etc/passwd" });
  PASS (lastError == VEAgentErrorParameters, "nor any other file");
  Replace ([VEExportSettings class], @selector (moviesFolder), movies);
}

static void
TestPlayback (VideoDocument *film)
{
  NSString *name = film.identifier;
  Call (@"transport", @{ @"document": name, @"action": @"play" });
  PASS (lastError == VEAgentErrorRefused, "an empty film does not play");
  VEClip *title = [VEClip titleClipWithText: @"Hello" durationSeconds: 4.0];
  [film.project.timeline.mainTrack addClip: title];
  [title release];
  [film.timelineController refreshAfterModelChange: nil];
  NSDictionary *answer = Call (@"transport", @{ @"document": name,
    @"action": @"seek", @"time": @"00:00:01:05" });
  PASS_EQUAL (answer[@"time"], @1.2, "a timecode is a time");
  Call (@"transport", @{ @"document": name, @"action": @"seek",
                         @"time": @4.5 });
  PASS (lastError == VEAgentErrorParameters, "beyond the end is refused");
  Call (@"transport", @{ @"document": name, @"action": @"jump" });
  PASS (lastError == VEAgentErrorParameters && Has (lastMessage, @"seek"),
        "an unknown action names the known ones");
  /* Proxies set to Ask asks once when a film plays badly, never at Play. */
  film.project.settings.proxyMode = VEProxyModeAsk;
  answer = Call (@"transport", @{ @"document": name, @"action": @"play" });
  PASS ([answer[@"playing"] boolValue], "it plays");
  answer = Call (@"transport", @{ @"document": name, @"action": @"stop" });
  PASS (![answer[@"playing"] boolValue] && ![film.viewerController isPlaying],
        "and stops");
}

/* Runs a script of the application with this input and returns what it
 * printed; the run loop goes on, as the script asks this process. */
static NSString *
RunScript (NSString *script, NSArray *arguments, NSString *input, int *status)
{
  NSString *out = [base stringByAppendingPathComponent: @"out"];
  NSString *in = [base stringByAppendingPathComponent: @"in"];
  [input ?: @"" writeToFile: in atomically: NO
                   encoding: NSUTF8StringEncoding error: NULL];
  NSTask *task = [[NSTask new] autorelease];
  NSString *path = [[[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent: @"../../VideoEdit.app/Resources"]
    stringByAppendingPathComponent: script];
  /* The shell opens the files, and is given the socket of this test, which
   * NSTask does not take over from -setenv. */
  [task setLaunchPath: @"/bin/sh"];
  [task setArguments: [@[ @"-c",
    (@"VIDEOEDIT_AGENT_SOCKET=$1; export VIDEOEDIT_AGENT_SOCKET; "
     @"in=$2 out=$3; shift 3; exec \"$0\" \"$@\" <\"$in\" >\"$out\" 2>&1"),
    path, [VEAgentServer defaultSocketPath], in, out ]
    arrayByAddingObjectsFromArray: arguments]];
  [task launchRegistered];
  for (int i = 0; i < 6000 && [task isRunning]; i++)
    VETestRun (0.01);
  *status = [task isRunning] ? -1 : [task terminationStatus];
  return [NSString stringWithContentsOfFile: out
                                   encoding: NSUTF8StringEncoding error: NULL];
}

static NSString *
Modern (int number, NSString *method, NSDictionary *params, NSString *version)
{
  NSMutableDictionary *all =
    [NSMutableDictionary dictionaryWithDictionary: params];
  all[@"_meta"] = @{ @"io.modelcontextprotocol/protocolVersion": version,
                     @"io.modelcontextprotocol/clientCapabilities": @{} };
  return VEAgentJSONString (@{ @"jsonrpc": @"2.0", @"id": @(number),
                               @"method": method, @"params": all });
}

static NSArray *
Talk (NSArray<NSString *> *lines)
{
  int status = 0;
  NSString *out = RunScript (@"videoedit-mcp", @[],
    [[lines componentsJoinedByString: @"\n"] stringByAppendingString: @"\n"],
    &status);
  NSMutableArray *answers = [NSMutableArray array];
  for (NSString *line in [out componentsSeparatedByString: @"\n"])
    if ([line length] > 0)
      [answers addObject: VEAgentJSONObject (line, NULL) ?: line];
  PASS (status == 0 && [answers count] > 0,
        "videoedit-mcp ends well (%d, %s)", status,
        status == 0 ? "" : [out UTF8String]);
  return answers;
}

static void
TestScripts (VideoDocument *film)
{
  int status = 0;
  NSString *out = RunScript (@"videoeditctl", @[ @"--raw", @"documents" ],
                             nil, &status);
  PASS (status == 0 && Has (out, film.identifier), "videoeditctl answers (%d, %s)",
        status, [out UTF8String]);
  out = RunScript (@"videoeditctl", @[ @"undo", @"document=film-x" ], nil,
                   &status);
  PASS (status == 1 && Has (out, @"-32002"), "and says what is wrong");

  NSArray *answers = Talk (@[
    (@"{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":"
     @"{\"protocolVersion\":\"2025-06-18\",\"capabilities\":{},"
     @"\"clientInfo\":{\"name\":\"x\",\"version\":\"1\"}}}"),
    @"{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}",
    @"{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}",
    @"{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"ping\"}",
    [NSString stringWithFormat: @"{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":"
      @"\"tools/call\",\"params\":{\"name\":\"control_playback\","
      @"\"arguments\":{\"document\":\"%@\",\"action\":\"seek\",\"time\":2},"
      @"\"_meta\":{\"progressToken\":1}}}", film.identifier],
    @"{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"server/discover\"}" ]);
  PASS ([answers count] == 5
          && [answers[0][@"result"][@"protocolVersion"]
               isEqual: @"2025-06-18"]
          && [answers[0][@"result"][@"serverInfo"][@"name"]
               isEqual: @"videoedit"], "the older revisions: initialize");
  NSArray *tools = answers[1][@"result"][@"tools"];
  NSArray *names = [tools valueForKey: @"name"];
  PASS ([names containsObject: @"apply_changes"]
          && [names containsObject: @"job"]
          && ![[tools[0] allKeys] containsObject: @"method"]
          && VEAgentIsBoolean (tools[0][@"annotations"][@"readOnlyHint"]),
        "the tools of the application (%s)",
        [[names componentsJoinedByString: @" "] UTF8String]);
  PASS (answers[1][@"result"][@"resultType"] == nil,
        "without what older clients do not know");
  PASS (Has (answers[3][@"result"][@"content"][0][@"text"], @"\"time\": 2"),
        "a tool does its work");
  PASS (answers[4][@"error"] != nil, "discover without a version is refused");

  [VEPreferences sharedPreferences].agentPicturesAllowed = NO;
  Call (@"picture", @{ @"time": @1 });
  PASS (lastError == VEAgentErrorRefused, "no pictures unless allowed");
  answers = Talk (@[
    Modern (1, @"server/discover", @{}, @"2026-07-28"),
    Modern (2, @"tools/list", @{}, @"2026-07-28"),
    Modern (3, @"tools/call", @{ @"name": @"undo_change", @"arguments":
      @{ @"document": film.identifier, @"x": @1 } }, @"2026-07-28"),
    Modern (4, @"tools/call", @{ @"name": @"nonsense" }, @"2026-07-28"),
    Modern (5, @"tools/list", @{}, @"2031-01-01"),
    @"no json" ]);
  NSDictionary *found = answers[0][@"result"];
  PASS ([found[@"supportedVersions"] containsObject: @"2026-07-28"]
          && [found[@"resultType"] isEqual: @"complete"]
          && found[@"ttlMs"] != nil && found[@"cacheScope"] != nil
          && Has (found[@"instructions"], @"describe_film"),
        "the revision 2026-07-28: server/discover");
  PASS ([answers[1][@"result"][@"tools"] isEqual: tools]
          && answers[1][@"result"][@"ttlMs"] != nil, "the same tools");
  PASS ([answers[2][@"result"][@"isError"] boolValue]
          && Has (answers[2][@"result"][@"content"][0][@"text"], @"x"),
        "what is refused is an answer of the tool");
  PASS ([answers[3][@"error"][@"code"] intValue] == -32602, "unknown tool");
  PASS ([answers[4][@"error"][@"code"] intValue] == -32022
          && [answers[4][@"error"][@"data"][@"supported"] count] > 0,
        "a revision that nobody knows yet");
  PASS ([answers[5][@"error"][@"code"] intValue] == -32700
          && answers[5][@"id"] == nil, "no JSON, and no id that is null");
  answers = Talk (@[ @"{\"jsonrpc\":\"2.0\",\"id\":null,\"method\":\"ping\"}",
                     @"{\"id\":1,\"method\":\"ping\"}",
                     @"{\"jsonrpc\":\"2.0\",\"id\":true,\"method\":\"ping\"}" ]);
  PASS_EQUAL ([answers valueForKeyPath: @"error.code"],
              (@[ @-32600, @-32600, @-32600 ]), "requests that are none");
}

/* The client gives up while videoedit-mcp waits for the job of its request. */
static void
TestCancelledRequest (void)
{
  NSTask *task = [[NSTask new] autorelease];
  NSPipe *input = [NSPipe pipe], *output = [NSPipe pipe];
  [task setLaunchPath: @"/bin/sh"];
  [task setArguments: @[ @"-c",
    @"VIDEOEDIT_AGENT_SOCKET=$1; export VIDEOEDIT_AGENT_SOCKET; exec \"$0\"",
    [[[[NSFileManager defaultManager] currentDirectoryPath]
      stringByAppendingPathComponent: @"../../VideoEdit.app/Resources"]
      stringByAppendingPathComponent: @"videoedit-mcp"],
    [VEAgentServer defaultSocketPath] ]];
  [task setStandardInput: input];
  [task setStandardOutput: output];
  [task launchRegistered];
  longJob = [@"" retain];
  NSString *(^line)(NSString *) = ^(NSString *text)
    { return [text stringByAppendingString: @"\n"]; };
  NSFileHandle *to = [input fileHandleForWriting];
  [to writeData: [line (Modern (1, @"tools/call",
    @{ @"name": @"describe_film", @"arguments": @{} }, @"2026-07-28"))
    dataUsingEncoding: NSUTF8StringEncoding]];
  for (int i = 0; i < 500 && [longJob length] == 0; i++)
    VETestRun (0.02);
  NSString *job = [[longJob copy] autorelease];
  VETestRun (0.5);
  PASS ([[[VEAgentJobs sharedJobs] answerForJob: job][@"state"]
          isEqual: @"running"], "a request waits for its job");
  [to writeData: [[line (@"{\"jsonrpc\":\"2.0\",\"method\":"
      @"\"notifications/cancelled\",\"params\":{\"requestId\":1}}")
    stringByAppendingString: line (Modern (2, @"tools/list", @{},
                                           @"2026-07-28"))]
    dataUsingEncoding: NSUTF8StringEncoding]];
  for (int i = 0; i < 250 && [[[VEAgentJobs sharedJobs]
         answerForJob: job][@"state"] isEqual: @"running"]; i++)
    VETestRun (0.02);
  PASS ([[[VEAgentJobs sharedJobs] answerForJob: job][@"state"]
          isEqual: @"cancelled"], "a cancelled request stops it");
  [to closeFile];
  for (int i = 0; i < 1000 && [task isRunning]; i++)
    VETestRun (0.01);
  PASS (![task isRunning] && [task terminationStatus] == 0, "and ends well");
  if ([task isRunning])
    [task terminate];
  NSString *said = [[[NSString alloc] initWithData:
    [[output fileHandleForReading] readDataToEndOfFile]
    encoding: NSUTF8StringEncoding] autorelease];
  PASS (!Has (said, @"\"id\": 1,") && Has (said, @"\"id\": 2,"),
        "it is not answered, the next one is");
  DESTROY (longJob);
}

static void
TestPicture (void)
{
  [VEPreferences sharedPreferences].agentPicturesAllowed = YES;
  [[NSData dataWithBytes: "abc" length: 3]
    writeToFile: [base stringByAppendingPathComponent: @"picture.png"]
     atomically: NO];
  NSDictionary *answer = Call (@"picture", @{ @"time": @1 });
  PASS ([answer[@"picture"][@"mimeType"] isEqual: @"image/png"]
          && answer[@"revision"] != nil, "pictures when they are allowed");
  /* The place holder's tool is not in the table of the application, so the
   * bridge is asked for its answer directly. */
  int status = 0;
  NSString *out = RunScript (@"../../Tests/Agent/picture-answer.py",
                             @[], VEAgentJSONString (answer), &status);
  PASS_EQUAL ([VEAgentJSONObject (out, NULL) valueForKey: @"type"],
              (@[ @"text", @"image" ]), "a picture is sent as a picture (%s)",
              [out UTF8String]);
}

static NSButton *
ButtonTitled (NSView *view, NSString *title)
{
  if ([view isKindOfClass: [NSButton class]]
      && [[(NSButton *) view title] isEqual: title])
    return (NSButton *) view;
  NSMutableArray *inside = [NSMutableArray arrayWithArray: [view subviews]];
  if ([view isKindOfClass: [NSTabView class]])
    for (NSTabViewItem *item in [(NSTabView *) view tabViewItems])
      [inside addObject: [item view]];
  for (NSView *subview in inside)
    {
      NSButton *found = ButtonTitled (subview, title);
      if (found != nil)
        return found;
    }
  return nil;
}

static NSString *
Copied (NSView *content)
{
  [ButtonTitled (content, _(@"Copy")) performClick: nil];
  return [[NSPasteboard generalPasteboard] stringForType: NSStringPboardType];
}

/* The sentence after a test of the connection. */
static NSString *
Tested (VEConnectPanel *panel)
{
  NSView *content = [[panel window] contentView];
  NSButton *test = ButtonTitled (content, _(@"Test Connection"));
  [test performClick: nil];
  for (int i = 0; i < 1500 && ![test isEnabled]; i++)
    VETestRun (0.02);
  return [[panel valueForKey: @"result"] stringValue];
}

/* The one beside the application, which it asks for its tools. */
static NSString *
Program (id self, SEL _cmd)
{
  return [[[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent: @"../../VideoEdit.app/Resources"]
    stringByAppendingPathComponent: @"videoedit-mcp"];
}

static NSString *
Broken (id self, SEL _cmd)
{
  return [base stringByAppendingPathComponent: @"broken-mcp"];
}

static NSTimeInterval
Impatient (id self, SEL _cmd)
{
  return 0.6;
}

static NSString *
NoProgram (id self, SEL _cmd, NSString *name)
{
  return nil;
}

static void
TestConnecting (BOOL allowed, VideoDocument *film)
{
  VEConnectPanel *panel = [VEConnectPanel sharedPanel];
  NSView *content = [[panel window] contentView];
  PASS ([[panel window] isVisible], "the panel for connecting opens");
  if (!allowed)
    {
      NSPopUpButton *kind = [panel valueForKey: @"kind"];
      NSTextField *word = [panel valueForKey: @"wordField"];
      NSTextField *advice = [panel valueForKey: @"adviceLabel"];
      NSButton *copy = ButtonTitled (content, _(@"Copy"));
      PASS ([word isEnabled] && ![copy isEnabled],
            "a command needs the word that starts the assistant");
      [word setStringValue: @"helper"];
      [[NSNotificationCenter defaultCenter]
        postNotificationName: NSControlTextDidChangeNotification object: word];
      NSString *command = Copied (content);
      PASS ([command hasPrefix: @"helper mcp add videoedit -- "]
              && [command hasSuffix: @"/videoedit-mcp"],
            "then it is complete (%s)", [command UTF8String]);
      NSString *first = [advice stringValue];

      [kind selectItemAtIndex: 1];
      [NSApp sendAction: [kind action] to: [kind target] from: kind];
      NSDictionary *entry = VEAgentJSONObject (Copied (content), NULL);
      NSString *path = entry[@"mcpServers"][@"videoedit"][@"command"];
      PASS ([[NSFileManager defaultManager] isExecutableFileAtPath: path]
              && ![word isEnabled] && ![[advice stringValue] isEqual: first],
            "the entry for a settings file is JSON with the program");

      [kind selectItemAtIndex: 2];
      [NSApp sendAction: [kind action] to: [kind target] from: kind];
      PASS_EQUAL (Copied (content), path, "or the path alone");
      PASS (Has (Tested (panel), @"Allow AI Agent Control"),
            "the test says that it is turned off");
      return;
    }

  Method method = class_getInstanceMethod ([VEAgentController class],
                                           @selector (connectionProgram));
  IMP program = method_setImplementation (method, (IMP) Program);
  NSString *sentence = Tested (panel);
  PASS (Has (sentence, [NSString stringWithFormat: @"\"%@\"",
                                 [film displayName]]),
        "the test reads the film (%s)", [sentence UTF8String]);
  IMP real = Replace ([VEToolLocator class], @selector (pathOfExecutable:),
                      (IMP) NoProgram);
  PASS (Has (Tested (panel), @"Python 3"), "Python is missing");
  Replace ([VEToolLocator class], @selector (pathOfExecutable:), real);

  method_setImplementation (method, (IMP) Broken);
  NSString *broken = Broken (nil, NULL);
  __block int ended = 0;
  [@"#!/bin/sh\necho 'no module named x' >&2\nexit 1\n"
    writeToFile: broken atomically: NO encoding: NSUTF8StringEncoding
          error: NULL];
  chmod ([broken fileSystemRepresentation], 0700);
  PASS (Has (Tested (panel), @"no module named x"),
        "a program that fails is quoted");
  for (int i = 0; i < 20; i++)
    [VEAgentConnectionTest testProgram: @"/bin/false" handler:
      ^(BOOL works, NSString *text) { ended += !works; }];
  for (int i = 0; i < 1000 && ended < 20; i++)
    VETestRun (0.02);
  PASS (ended == 20, "one that ends before it is asked does no harm");
  [@"#!/bin/sh\nexec sleep 20\n" writeToFile: broken atomically: NO
    encoding: NSUTF8StringEncoding error: NULL];
  IMP patience = Replace ([VEAgentConnectionTest class], @selector (patience),
                          (IMP) Impatient);
  PASS (Has (Tested (panel), @"in time"), "one that says nothing is ended");
  Replace ([VEAgentConnectionTest class], @selector (patience), patience);
  method_setImplementation (method, program);
  [[panel window] close];
}

static void
TestPreferences (VideoDocument *film)
{
  VEPreferencesPanel *panel = [VEPreferencesPanel sharedPanel];
  [panel show];
  NSView *content = [[panel window] contentView];
  NSButton *control = ButtonTitled (content, _(@"Allow AI Agent Control"));
  NSButton *pictures = ButtonTitled (content, _(@"Allow Pictures of the Film"));
  PASS (control != nil && [control state] == NSOffState
          && ![pictures isEnabled] && [pictures state] == NSOffState,
        "both are off at first");
  PASS ([[control toolTip] length] > 0 && [[pictures toolTip] length] > 0,
        "and explained");
  PASS_EQUAL ([Status (film) statusText], @"", "the window says nothing");
  int status = 0;
  NSString *out = RunScript (@"videoeditctl", @[ @"ping" ], nil, &status);
  PASS (status == 1 && Has (out, @"Preferences"),
        "nobody can connect, and learns where it is turned on");
  NSArray *answers = Talk (@[
    @"{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/list\"}",
    (@"{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\",\"params\":"
     @"{\"name\":\"undo_change\",\"arguments\":{}}}") ]);
  PASS ([answers[0][@"result"][@"tools"] count] > 5
          && [answers[1][@"result"][@"isError"] boolValue]
          && Has (answers[1][@"result"][@"content"][0][@"text"],
                  @"Preferences"),
        "the tools are there all the same, and say it too");

  [ButtonTitled (content, _(@"Connect an Assistant...")) performClick: nil];
  TestConnecting (NO, nil);
  [control performClick: nil];
  PASS (agent.serving && [VEPreferences sharedPreferences].agentControlAllowed
          && [pictures isEnabled], "a click turns it on");
  PASS (Has ([Status (film) statusText], @"On"), "the window shows it");
  TestConnecting (YES, film);
  VEAgentController *second = [[VEAgentController alloc] init];
  [second startIfAllowed];
  PASS (!second.serving && [second.problem length] > 0,
        "a second one says why it cannot (%s)", [second.problem UTF8String]);
  [second release];
  PASS (agent.serving && [[NSFileManager defaultManager] fileExistsAtPath:
          [VEAgentServer defaultSocketPath]], "and leaves the first alone");
}

int
main (void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  base = [[NSTemporaryDirectory () stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-agent-%d", (int) getpid ()]] retain];
  mkdir ([base fileSystemRepresentation], 0700);
  setenv ("VIDEOEDIT_AGENT_SOCKET", [[base stringByAppendingPathComponent:
    @"agent.sock"] fileSystemRepresentation], 1);
  Replace ([VEAgentReader class], @selector (methods), (IMP) Methods);
  Replace ([VEAgentReader class],
           @selector (callMethod:params:document:error:), (IMP) CallMethod);

  [VEDocumentController sharedDocumentController];
  [NSApplication sharedApplication];
  [NSApp finishLaunching];
  [[VEPreferences sharedPreferences] resetToDefaults];
  agent = [VEAgentController sharedController];
  for (NSDocument *document in [NSArray arrayWithArray:
         [[NSDocumentController sharedDocumentController] documents]])
    [document close];

  VideoDocument *film = TestFilms ();
  TestPreferences (film);
  TestParams (film);
  TestChanges (film);
  TestSaving (film);
  TestPlayback (film);
  TestScripts (film);
  TestCancelledRequest ();
  TestPicture ();

  [agent setAllowed: NO error: NULL];
  PASS (!agent.serving && [[Status (film) statusText] length] == 0
          && ![[NSFileManager defaultManager] fileExistsAtPath:
                [VEAgentServer defaultSocketPath]], "off is off at once");
  [film close];
  VETestRun (0.1);
  [[VEPreferences sharedPreferences] resetToDefaults];
  [[NSFileManager defaultManager] removeItemAtPath: base error: NULL];
  [arp release];
  return 0;
}
