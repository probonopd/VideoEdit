/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Record and Stream as the user meets it: the button in the Record
 * window, the window that asks about the stream, the connection before
 * the countdown, the recording, and the report. YouTube is standin.py and
 * the server that takes the stream is rtmpgate.py, both on 127.0.0.1; the
 * real service is never contacted. A recording without a stream must not
 * touch any of it, and nothing of VideoEdit may be on a screen that is
 * streamed. */

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "Testing.h"
#import "VECaptureController.h"
#import "VELiveFeed.h"
#import "VECapturePanel.h"
#import "VECaptureSession.h"
#import "VECaptureSource.h"
#import "VEErrorPanel.h"
#import "VELiveBroadcast.h"
#import "VELiveCoordinator.h"
#import "VELivePanel.h"
#import "VELiveSender.h"
#import "VELiveSettings.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VESoundInput.h"
#import "VEUploadAccount.h"
#import "VEUploadCoordinator.h"
#import "VEUploadErrors.h"
#import "VEUploadStore.h"
#import "VEUploadTestServer.h"
#import "VideoDocument.h"
#include <unistd.h>

static VEUploadTestServer *server;
static VEUploadStore *store;
static NSString *folder;
static NSString * const kKey = @"k3y-of-the-panel-test-4e1b";
static NSString *said;
static VELiveReport *report;

static void Replace(Class where, SEL name, IMP code)
{
  method_setImplementation(class_getInstanceMethod(where, name), code);
}

static void NoteMessage(id self, SEL _cmd, NSString *message, NSString *text,
                        NSString *detail)
{
  [said release];
  said = [[NSString alloc] initWithFormat: @"%@ %@", message, text];
}

static void NoteReport(id self, SEL _cmd, VELiveReport *shown)
{
  [report release];
  report = [shown retain];
}

static id NoMicrophones(id self, SEL _cmd)
{
  return @[];
}

static id NoComputerSound(id self, SEL _cmd)
{
  return nil;
}

static void RunUntil(double seconds, BOOL (^done)(void))
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while (!done() && [until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
      beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

static NSString *TextOf(NSView *view)
{
  NSMutableString *text = [NSMutableString string];
  if ([view isKindOfClass: [NSTextField class]])
    [text appendFormat: @"%@\n", [(NSTextField *)view stringValue]];
  for (NSView *sub in [view subviews])
    [text appendString: TextOf(sub)];
  return text;
}

static NSUInteger ControlsWithoutToolTip(NSView *view)
{
  NSUInteger count = 0;
  if ([view isKindOfClass: [NSControl class]]
      && ([(NSControl *)view action] != NULL
          || ([view isKindOfClass: [NSTextField class]]
              && [(NSTextField *)view isEditable]))
      && [[view toolTip] length] == 0)
    {
      NSLog(@"no tooltip: %@", view);
      count++;
    }
  for (NSView *sub in [view subviews])
    count += ControlsWithoutToolTip(sub);
  return count;
}

/* Answers the question before a public stream. */
@interface Answerer : NSObject
{
@public
  NSString *asked;
  NSInteger answer;
}
@end

@implementation Answerer
- (void)answerQuestion
{
  NSWindow *window = [NSApp modalWindow];
  if (window == nil)
    return;
  [asked release];
  asked = [TextOf([window contentView]) copy];
  [NSApp stopModalWithCode: answer];
  [NSApp postEvent: [NSEvent otherEventWithType: NSApplicationDefined
                                       location: NSZeroPoint
                                  modifierFlags: 0 timestamp: 0
                                   windowNumber: 0 context: nil
                                        subtype: 0 data1: 0 data2: 0]
           atStart: NO];
}
- (void)arm
{
  [asked release];
  asked = nil;
  [self performSelector: @selector(answerQuestion) withObject: nil
             afterDelay: 0.5
                inModes: @[ NSModalPanelRunLoopMode ]];
}
@end

static NSArray *NamesIn(NSString *directory)
{
  return [[[NSFileManager defaultManager]
            contentsOfDirectoryAtPath: directory error: NULL]
           sortedArrayUsingSelector: @selector(compare:)] ?: @[];
}

static NSString *Output(NSString *command)
{
  FILE *pipe = popen([command UTF8String], "r");
  NSMutableData *data = [NSMutableData data];
  char buffer[4096];
  size_t got;
  while ((got = fread(buffer, 1, sizeof buffer, pipe)) > 0)
    [data appendBytes: buffer length: got];
  pclose(pipe);
  return [[[NSString alloc] initWithData: data
                                encoding: NSUTF8StringEncoding] autorelease];
}

static int PicturesIn(NSString *file)
{
  return [Output([NSString stringWithFormat:
    @"ffprobe -v error -count_packets -select_streams v:0 -show_entries "
    @"stream=nb_read_packets -of csv=p=0 \"%@\" 2>/dev/null", file]) intValue];
}

static NSUInteger VisibleWindows(void)
{
  NSUInteger count = 0;
  for (NSWindow *window in [NSApp windows])
    if ([window isVisible])
      {
        NSLog(@"visible: %@ %@", [window title], window);
        count++;
      }
  return count;
}

static void Stop(VECapturePanel *panel)
{
  [panel toggleRecording: nil];
  RunUntil(30.0, ^{ return (BOOL)![panel isRecording]; });
}

/* Start Recording alone: nothing of the stream may stir. */
static void CheckPlainRecording(VideoDocument *document, VECapturePanel *panel)
{
  NSArray *before = NamesIn(store.directory);
  PASS([panel streamButton] != nil && [[panel streamButton] isEnabled],
       "the Record window offers Record and Stream");
  PASS([[[panel streamButton] toolTip] length] > 0, "with a tooltip");
  PASS(NSMaxX([[panel streamButton] frame])
         < NSMinX([[panel recordButton] frame])
       && NSMaxX([[panel recordButton] frame])
            < NSWidth([[[panel window] contentView] frame]),
       "beside Start Recording, not under it");
  [panel toggleRecording: nil];
  RunUntil(10.0, ^{
    return (BOOL)([panel capture].state == VECaptureStateRecording); });
  RunUntil(2.0, ^{ return NO; });
  VELiveCoordinator *live = [VELiveCoordinator sharedCoordinator];
  PASS([panel isRecording] && ![live isActive] && live.sender == nil
       && [live statusText] == nil,
       "a recording without a stream starts nothing of the stream");
  /* Other tests run on this machine: only what this one started. */
  NSString *ps = Output([NSString stringWithFormat:
    @"ps -eo ppid=,pgid=,args= | awk '$1 == %d || $2 == %d'",
    (int)getpid(), (int)getpgrp()]);
  PASS([ps rangeOfString: @"ffmpeg"].location != NSNotFound
       && [ps rangeOfString: @"f=fifo"].location == NSNotFound
       && [ps rangeOfString: @"-f flv"].location == NSNotFound
       && [ps rangeOfString: @"picture.in"].location == NSNotFound,
       "its FFmpeg has no second output and no sender runs");
  Stop(panel);
  RunUntil(10.0, ^{ return (BOOL)([document.project.assets count] == 1); });
  PASS([NamesIn(store.directory) isEqual: before],
       "and nothing was written where the stream keeps its files (%s)",
       [[NamesIn(store.directory) componentsJoinedByString: @" "] UTF8String]);
  NSArray *made = NamesIn(folder);
  PASS([made count] == 2
       && [[[made objectAtIndex: 0] pathExtension] isEqual: @"events"]
       && [[[made objectAtIndex: 1] pathExtension] isEqual: @"mkv"],
       "the recording is the film and its events, as before (%s)",
       [[made componentsJoinedByString: @" "] UTF8String]);
  PASS(report == nil && said == nil, "nothing is reported about a stream");
}

static void CheckLivePanel(VECapturePanel *panel)
{
  VELivePanel *live = [VELivePanel sharedPanel];
  __block VELivePlan *got = nil;
  __block int answers = 0;
  VEUploadTestSetClient(nil);
  [live showForRate: 30 name: @"My Film" completion: ^(VELivePlan *plan) {
    got = [plan retain];
    answers++;
  }];
  PASS([[live window] isVisible]
       && [[live.wayPopup selectedItem] tag] == 1
       && ![[live.wayPopup itemAtIndex: 0] isEnabled],
       "without a client ID only a Stream Key can be used (%d %d %d)",
       (int)[[live window] isVisible], (int)[[live.wayPopup selectedItem] tag],
       (int)[[live.wayPopup itemAtIndex: 0] isEnabled]);
  PASS([[live.serverField stringValue] hasPrefix: @"rtmps://"]
       && [[live.keyField stringValue] length] == 0
       && [live.keyField isKindOfClass: [NSSecureTextField class]],
       "the server is YouTube's RTMPS address and the key is typed hidden");
  PASS(ControlsWithoutToolTip([[live window] contentView]) == 0,
       "every control explains itself");
  NSString *warning = [live.warning stringValue];
  PASS([warning rangeOfString:
          [[VECaptureController stopShortcut] notation]].location != NSNotFound
       && [warning rangeOfString: @"passwords"].location != NSNotFound,
       "the words before the start name the shortcut and what is seen");
  PASS([[live.qualityNote stringValue] length] > 0
       && [[live.qualityPopup selectedItem] representedObject]
            == [VELiveQuality suggestedQualityForRate: 30],
       "a quality is suggested with its reason: %s",
       [[live.qualityNote stringValue] UTF8String]);

  [live goLive: nil];
  PASS(said != nil && answers == 0, "without a key nothing starts: %s",
       [said UTF8String]);
  [live.keyField setStringValue: kKey];
  [live.serverField setStringValue: @"rtmp://example.com/live2"];
  PASS([[[live reasonAgainstStream] localizedRecoverySuggestion]
         rangeOfString: @"rtmps"].location != NSNotFound,
       "a server without encryption is refused: %s",
       [[[live reasonAgainstStream] localizedRecoverySuggestion] UTF8String]);
  [live.serverField setStringValue:
    @"rtmps://a.example/live2rtmps://a.rtmps.youtube.com:443/live2"];
  PASS([live reasonAgainstStream] != nil,
       "two addresses in one are refused");
  [live.serverField setStringValue: @"rtmp://127.0.0.1:9/live2"];
  PASS([live reasonAgainstStream] == nil, "except this computer itself");
  [live.keepKeyCheckbox setState: NSOnState];
  [live goLive: nil];
  NSString *kept = [store pathOfFileNamed: @"live-key.plist"];
  PASS(answers == 1 && got != nil && !got.usesAccount
       && [got.target.key isEqual: kKey] && ![[live window] isVisible],
       "Go Live hands on the plan");
  PASS(VEUploadTestMode(kept) == 0600, "a key that is kept is for the "
       "user alone");
  NSString *defaults = [[[NSUserDefaults standardUserDefaults]
    dictionaryRepresentation] description];
  PASS([defaults rangeOfString: kKey].location == NSNotFound,
       "and not in the defaults");
  [got release];
  got = nil;
  [live showForRate: 30 name: @"My Film" completion: ^(VELivePlan *plan) {
    got = [plan retain];
    answers++;
  }];
  PASS([[live.keyField stringValue] isEqual: kKey], "it is there next time");
  [live.keepKeyCheckbox setState: NSOffState];
  [live goLive: nil];
  PASS(![[NSFileManager defaultManager] fileExistsAtPath: kept],
       "and forgotten when it is not to be kept");
  [got release];
  got = nil;

  /* With the account. */
  VEUploadTestSetClient(@"test-client.apps.googleusercontent.com");
  VEUploadAccount *account = [VEUploadCoordinator sharedCoordinator].account;
  PASS(VEUploadTestSignIn(account, @[ VEUploadScopeCaptions ]) == nil,
       "signed in at the stand-in");
  [live showForRate: 30 name: @"My Film" completion: ^(VELivePlan *plan) {
    got = [plan retain];
    answers++;
  }];
  PASS([[live.wayPopup selectedItem] tag] == 0
       && [[live.visibilityPopup selectedItem] tag] == 0
       && [live.kidsYes state] == NSOffState
       && [live.kidsNo state] == NSOffState
       && [[live.titleField stringValue] isEqual: @"My Film"]
       && ![live.keyField isEnabled],
       "signed in: Private is chosen, nothing about children, the title "
       "is the project's");
  PASS([[[live reasonAgainstStream] localizedRecoverySuggestion]
         rangeOfString: @"children"].location != NSNotFound,
       "the answer about children is asked for");
  [live.kidsNo performClick: nil];
  [live.titleField setStringValue: @"A <b> title"];
  PASS([live reasonAgainstStream] != nil, "a title YouTube refuses is "
       "refused here");
  [live.titleField setStringValue: @"My Film"];
  PASS([live reasonAgainstStream] == nil, "then nothing is in the way");
  [live.visibilityPopup selectItemWithTag: 2];
  Answerer *answerer = [[Answerer new] autorelease];
  answerer->answer = NSAlertFirstButtonReturn;
  [answerer arm];
  int was = answers;
  [live goLive: nil];
  PASS(answerer->asked != nil
       && [answerer->asked rangeOfString: @"Stand-in Channel"].location
            != NSNotFound
       && answers == was && [[live window] isVisible],
       "Public asks once more and names the channel; Cancel stays (%s)",
       [[answerer->asked stringByReplacingOccurrencesOfString: @"\n"
                                                   withString: @" "]
         UTF8String]);
  [live cancel: nil];
  PASS(answers == was + 1 && got == nil && ![[live window] isVisible],
       "Cancel closes the window and nothing happens");
  PASS([[server state][@"live_calls"] count] == 0,
       "YouTube has heard nothing so far");
}

/* Through the windows as the user goes. */
static VideoDocument *film;

static BOOL Begin(VECapturePanel *panel, void (^fill)(VELivePanel *live))
{
  /* The Record window closes after a recording. */
  [panel showForDocument: film];
  VELivePanel *live = [VELivePanel sharedPanel];
  [said release];
  said = nil;
  [report release];
  report = nil;
  [panel recordAndStream: nil];
  if (![[live window] isVisible])
    return NO;
  fill(live);
  [live goLive: nil];
  RunUntil(2.0, ^{ return (BOOL)([panel isConnecting] || said != nil); });
  return [panel isConnecting];
}

static void CheckStreamWithKey(VideoDocument *document, VECapturePanel *panel)
{
  NSString *place = [folder stringByAppendingString: @"-gate1"];
  VELiveTestGate *gate = [VELiveTestGate gateWithKey: kKey directory: place
                                                 tls: NO];
  VELiveCoordinator *live = [VELiveCoordinator sharedCoordinator];
  NSUInteger assets = [document.project.assets count];

  /* A key the server does not know. */
  BOOL began = Begin(panel, ^(VELivePanel *window) {
    [window.wayPopup selectItemWithTag: 1];
    [window wayChanged: nil];
    [window.serverField setStringValue: gate.server];
    [window.keyField setStringValue: @"not-the-key"];
  });
  PASS(began && ![panel isRecording]
       && [[[panel recordButton] title] isEqual: @"Cancel"],
       "the server is asked before anything is recorded");
  live.patience = 12.0;
  RunUntil(20.0, ^{ return (BOOL)(said != nil); });
  PASS(said != nil && ![panel isRecording] && ![panel isConnecting]
       && ![live isActive],
       "a key that is refused is said before the countdown: %s",
       [said UTF8String]);
  PASS([said rangeOfString: @"not-the-key"].location == NSNotFound,
       "without repeating the key");
  PASS([document.project.assets count] == assets
       && [NamesIn(folder) count] == 2,
       "and nothing was recorded (%s)",
       [[NamesIn(folder) componentsJoinedByString: @" "] UTF8String]);
  RunUntil(8.0, ^{
    return (BOOL)![[NSFileManager defaultManager] fileExistsAtPath:
      [store pathOfFileNamed: @"live-stream.ffpreset"]]; });
  PASS(![[NSFileManager defaultManager] fileExistsAtPath:
          [store pathOfFileNamed: @"live-stream.ffpreset"]]
       && ![[NSFileManager defaultManager] fileExistsAtPath:
          [store.directory stringByAppendingPathComponent: @"live-feed"]],
       "the key file and the pipes are gone again (%s)",
       [[NamesIn(store.directory) componentsJoinedByString: @" "] UTF8String]);

  /* Cancelled while it connects. */
  live.patience = 40.0;
  began = Begin(panel, ^(VELivePanel *window) {
    [window.wayPopup selectItemWithTag: 1];
    [window wayChanged: nil];
    [window.serverField setStringValue: @"rtmp://127.0.0.1:9/live2"];
    [window.keyField setStringValue: kKey];
  });
  RunUntil(1.5, ^{ return NO; });
  [panel toggleRecording: nil];
  PASS(began && ![panel isConnecting] && ![live isActive]
       && ![panel isRecording] && said == nil
       && [[[panel recordButton] title] isEqual: @"Start Recording"],
       "Cancel gives up a connection that does not come about");

  /* The right key. */
  began = Begin(panel, ^(VELivePanel *window) {
    [window.wayPopup selectItemWithTag: 1];
    [window wayChanged: nil];
    [window.serverField setStringValue: gate.server];
    [window.keyField setStringValue: kKey];
  });
  PASS(began, "connecting (%s)", [[panel statusText] UTF8String]);
  RunUntil(30.0, ^{
    return (BOOL)([panel capture].state == VECaptureStateRecording
                  || said != nil); });
  PASS([panel capture].state == VECaptureStateRecording && [live isActive],
       "the recording begins when the server takes the stream (%s)",
       said ? [said UTF8String] : "-");
  RunUntil(4.0, ^{ return NO; });
  PASS(VisibleWindows() == 0,
       "nothing of VideoEdit is on the screen that is streamed");
  PASS([live isLive] && [[panel statusText] rangeOfString: @"Live"].location
       != NSNotFound, "it is live (%s)", [[panel statusText] UTF8String]);
  NSString *ps = Output(@"ps -eo args= | grep -v rtmpgate.py");
  PASS([ps rangeOfString: kKey].location == NSNotFound,
       "the key is in no command line");
  Stop(panel);
  RunUntil(10.0, ^{
    return (BOOL)([document.project.assets count] == assets + 1); });
  PASS([document.project.assets count] == assets + 1,
       "the recording is in the project (%d then %d)", (int)assets,
       (int)[document.project.assets count]);
  RunUntil(30.0, ^{ return (BOOL)(report != nil); });
  PASS(report != nil && ![live isActive] && report.link == nil,
       "then the stream is reported: %s / %s",
       [report.headline UTF8String],
       [[report.text stringByReplacingOccurrencesOfString: @"\n"
                                               withString: @" "] UTF8String]);
  PASS([report.text rangeOfString: @"YouTube Studio"].location != NSNotFound
       && [report.text rangeOfString: kKey].location == NSNotFound,
       "with a stream key it says where the video is decided");
  [gate stop];
  NSString *last = [[gate files] lastObject];
  int pictures = PicturesIn(last);
  NSArray *made = NamesIn(folder);
  NSString *film = nil;
  for (NSString *name in made)
    if ([[name pathExtension] isEqual: @"mkv"])
      film = [folder stringByAppendingPathComponent: name];
  PASS(pictures > 150, "the server got the stream: %d pictures", pictures);
  PASS([made count] == 4 && PicturesIn(film) > 100,
       "and the recording is there: %d pictures", PicturesIn(film));
  PASS([NamesIn(store.directory) indexOfObject: @"live-stream.ffpreset"]
         == NSNotFound
       && [NamesIn(store.directory) indexOfObject: @"live-feed"] == NSNotFound
       && [NamesIn(store.directory) indexOfObject: @"live-key.plist"]
            == NSNotFound,
       "no key is left behind (%s)",
       [[NamesIn(store.directory) componentsJoinedByString: @" "] UTF8String]);
  NSString *log = [NSString stringWithContentsOfFile:
    [store pathOfFileNamed: @"live-stream.log"]
    encoding: NSISOLatin1StringEncoding error: NULL];
  PASS([log rangeOfString: kKey].location == NSNotFound,
       "the log does not hold it");
  [[NSFileManager defaultManager] removeItemAtPath: place error: NULL];
}

static void CheckStreamWithAccount(VideoDocument *document,
                                   VECapturePanel *panel)
{
  NSString *place = [folder stringByAppendingString: @"-gate2"];
  VELiveTestGate *gate = [VELiveTestGate gateWithKey: kKey directory: place
                                                 tls: NO];
  VELiveCoordinator *live = [VELiveCoordinator sharedCoordinator];
  void (^fill)(VELivePanel *) = ^(VELivePanel *window) {
    [window.wayPopup selectItemWithTag: 0];
    [window wayChanged: nil];
    [window.titleField setStringValue: @"First try"];
    [window.kidsNo performClick: nil];
  };
  [server control: @{ @"ingest": @{ @"address": gate.server, @"key": kKey },
                      @"live_calls": @[] }];

  /* A channel that may not stream. */
  [server control: @{ @"faults": @{ @"live POST liveStreams":
    @[ @{ @"code": @403, @"reason": @"liveStreamingNotEnabled" } ] } }];
  Begin(panel, fill);
  RunUntil(15.0, ^{ return (BOOL)(said != nil); });
  PASS(said != nil && ![panel isRecording] && ![live isActive]
       && [said rangeOfString: @"not enabled"].location != NSNotFound,
       "a channel without live streaming is told so before the "
       "countdown: %s", [said UTF8String]);

  /* YouTube never sees the stream. */
  live.patience = 15.0;
  Begin(panel, fill);
  RunUntil(35.0, ^{ return (BOOL)(said != nil); });
  PASS(said != nil && ![panel isRecording]
       && [said rangeOfString: @"does not see"].location != NSNotFound,
       "a stream that YouTube does not see is not begun: %s",
       [said UTF8String]);
  RunUntil(10.0, ^{
    return (BOOL)([[server state][@"live_broadcasts"] count] == 0); });
  PASS([[server state][@"live_broadcasts"] count] == 0
       && [[server state][@"live_streams"] count] == 0
       && [VELiveBroadcast eventLeftInStore: store] == nil,
       "and the broadcast is removed again");
  live.patience = 40.0;

  PASS(Begin(panel, fill), "connecting (%s)", [[panel statusText] UTF8String]);
  RunUntil(25.0, ^{ return (BOOL)(live.sender.sendingFor > 4.5); });
  PASS(![panel isRecording] && said == nil,
       "the recording waits until YouTube reports the stream");
  [server control: @{ @"stream_status": @"active", @"life_cycle": @"live" }];
  RunUntil(30.0, ^{
    return (BOOL)([panel capture].state == VECaptureStateRecording
                  || said != nil); });
  PASS([panel capture].state == VECaptureStateRecording,
       "and begins then (%s)", said ? [said UTF8String] : "-");
  NSDictionary *broadcast =
    [[[server state][@"live_broadcasts"] allValues] firstObject];
  PASS([broadcast[@"status"][@"privacyStatus"] isEqual: @"private"]
       && [broadcast[@"snippet"][@"title"] isEqual: @"First try"],
       "the broadcast is private and has the title");
  RunUntil(3.0, ^{ return NO; });
  PASS(VisibleWindows() == 0,
       "nothing of VideoEdit is on the screen that is streamed");
  Stop(panel);
  RunUntil(30.0, ^{ return (BOOL)(report != nil); });
  broadcast = [[[server state][@"live_broadcasts"] allValues] firstObject];
  PASS(report != nil && [broadcast[@"life"] isEqual: @"complete"]
       && [[server state][@"live_streams"] count] == 0
       && [VELiveBroadcast eventLeftInStore: store] == nil,
       "at the end the broadcast is complete on YouTube");
  PASS([report.link rangeOfString: @"/watch"].location != NSNotFound
       && [report.text rangeOfString: @"keeps a video"].location != NSNotFound,
       "the report has the link and says that a video is kept: %s",
       [[report.text stringByReplacingOccurrencesOfString: @"\n"
                                               withString: @" "] UTF8String]);
  [gate stop];
  PASS(PicturesIn([[gate files] lastObject]) > 100, "the server got it");

  /* Left behind by a crash. */
  [server control: @{ @"stream_status": @"ready",
                      @"live_broadcasts": @{} }];
  VEUploadCoordinator *upload = [VEUploadCoordinator sharedCoordinator];
  VELiveBroadcast *api = [[[VELiveBroadcast alloc]
    initWithAccount: upload.account
               http: [[[VEUploadHTTP alloc]
                        initWithEndpoints: upload.endpoints] autorelease]]
    autorelease];
  VELiveEvent *event = [api createWithTitle: @"Crashed" privacy: @"private"
                                madeForKids: NO
                                    quality: [VELiveQuality
                                      suggestedQualityForRate: 30]
                                      error: NULL];
  [server control: @{ @"life_cycle": @"live" }];
  [report release];
  report = nil;
  /* And the key file and the pipes of that stream. */
  [@"rtmp_playpath=left-key\n" writeToFile:
    [store pathOfFileNamed: @"live-stream.ffpreset"] atomically: YES
    encoding: NSUTF8StringEncoding error: NULL];
  [[NSFileManager defaultManager] createDirectoryAtPath:
    [store.directory stringByAppendingPathComponent: @"live-feed"]
    withIntermediateDirectories: YES attributes: nil error: NULL];
  [live clearLeftovers];
  PASS([NamesIn(store.directory) indexOfObject: @"live-stream.ffpreset"]
         == NSNotFound
       && [NamesIn(store.directory) indexOfObject: @"live-feed"] == NSNotFound,
       "the key file and the pipes that a crash left are removed at the "
       "start");
  [live endBroadcastLeftBehind];
  RunUntil(15.0, ^{ return (BOOL)(report != nil); });
  broadcast = [[[server state][@"live_broadcasts"] allValues] firstObject];
  PASS(event != nil && report != nil
       && [broadcast[@"life"] isEqual: @"complete"]
       && [VELiveBroadcast eventLeftInStore: store] == nil
       && [report.text rangeOfString: @"Crashed"].location != NSNotFound,
       "a broadcast that a crash left live is ended at the next start, "
       "and said: %s", [report.text UTF8String]);
  [[NSFileManager defaultManager] removeItemAtPath: place error: NULL];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  START_SET("Record and Stream")
  Replace(object_getClass([VEErrorPanel class]),
          @selector(presentMessage:explanation:detail:), (IMP)NoteMessage);
  Replace([VELiveCoordinator class], @selector(showReport:),
          (IMP)NoteReport);
  /* Never the machine's own sound inputs. */
  Replace(object_getClass([VESoundInput class]), @selector(microphones),
          (IMP)NoMicrophones);
  Replace(object_getClass([VESoundInput class]), @selector(computerSound),
          (IMP)NoComputerSound);
  server = [VEUploadTestServer startedServer];
  store = VEUploadTestStore();
  [[VEUploadCoordinator sharedCoordinator] useEndpoints: server.endpoints
                                                  store: store];
  [store prepare: NULL];

  VideoDocument *document = [VideoDocument new];
  NSString *storeDir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-live-ui-%d", (int)getpid()]];
  document.recoveryStore =
    [[[VERecoveryStore alloc] initWithDirectory: storeDir] autorelease];
  film = document;
  [document makeWindowControllers];
  [document showWindows];
  folder = [[NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-live-panel-%d", (int)getpid()]] retain];
  VECapturePanel *panel = [VECapturePanel sharedPanel];
  panel.folder = folder;
  [panel showForDocument: document];
  [[panel sourcePopup] selectItemAtIndex: 0];
  [[panel countdownPopup] selectItemAtIndex: 0];
  PASS([[[panel sourcePopup] selectedItem] tag] == VECaptureKindScreen,
       "the whole screen of the test display is recorded");

  CheckPlainRecording(document, panel);
  CheckLivePanel(panel);
  CheckStreamWithKey(document, panel);
  CheckStreamWithAccount(document, panel);

  RunUntil(3.0, ^{ return NO; });
  NSString *left = Output([NSString stringWithFormat:
    @"ps -eo ppid=,args= | awk '$1 == %d' | grep -c '[p]rintf q'",
    (int)getpid()]);
  PASS([left intValue] == 0, "no helper program is left running (%s)",
       [[Output([NSString stringWithFormat:
          @"ps -eo ppid=,etimes=,args= | awk '$1 == %d' | grep '[p]rintf q' "
          @"| cut -c1-400", (int)getpid()])
          stringByReplacingOccurrencesOfString: @"\n" withString: @" // "]
         UTF8String]);

  [[panel window] close];
  [document close];
  [server stop];
  NSFileManager *files = [NSFileManager defaultManager];
  [files removeItemAtPath: store.directory error: NULL];
  [files removeItemAtPath: folder error: NULL];
  [files removeItemAtPath: storeDir error: NULL];
  END_SET("Record and Stream")
  [pool release];
  return 0;
}
