/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* File > Record... records the screen, a camera, or sound alone with no
 * picture, and puts what was recorded into the project's library and into
 * the film. Only the isolated test display is recorded here, never a
 * camera or a real sound input (AGENTS.md): the microphone of this test is
 * a tone that FFmpeg makes. Needs DISPLAY. */

#import <AppKit/AppKit.h>
#include <fcntl.h>
#include <sys/stat.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "ViewerController.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VECapturePanel.h"
#import "VECaptureController.h"
#import "VECaptureOverlay.h"
#import "VELevelMeterView.h"
#import "VEErrorPanel.h"
#import "VEInputEvents.h"
#import "MediaLibraryController.h"
#import "TimelineController.h"
#import "VEClip+Keystrokes.h"
#import "VECommandStack.h"
#import "VEMediaAsset.h"
#import "VETimeline.h"
#import "VETimelineLayout.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import <objc/runtime.h>
#import "VERecoveryStore.h"
#import "VEJackLink.h"
#include <unistd.h>

@interface VECapturePanel (CaptureTestAccess)
@end

/* Keeps the types of the method, which are a part of its name here. */
static void Replace(Class where, SEL name, IMP code)
{
  Method method = class_getInstanceMethod(where, name);
  method_setImplementation(method, code);
}

static BOOL expectsProblem = NO;
static int problems = 0;

static void NoteMessage(id self, SEL _cmd, NSString *message, NSString *text,
                        NSString *detail)
{
  problems++;
  PASS(expectsProblem, "%s: %s %s",
       expectsProblem ? "the user is told" : "no error",
       [message UTF8String], [text UTF8String]);
}

static VESoundInput *Tone(NSString *name, int frequency)
{
  return [VESoundInput inputWithSystem: @"lavfi"
    device: [NSString stringWithFormat:
              @"sine=frequency=%d:sample_rate=48000,arealtime,"
              @"asetpts=RTCTIME/(TB*1000000)", frequency]
      name: name isDefault: YES];
}

static NSString *deadMicrophone = nil;

static id FakeMicrophones(id self, SEL _cmd)
{
  if (deadMicrophone != nil)
    return @[ [VESoundInput inputWithSystem: @"s16le" device: deadMicrophone
                                       name: @"Dead" isDefault: YES] ];
  return @[ Tone(@"Test Headset", 440) ];
}

static id FakeComputerSound(id self, SEL _cmd)
{
  return Tone(@"Test Speakers", 660);
}

static id NoComputerSound(id self, SEL _cmd)
{
  return nil;
}

static BOOL jackIsBuiltIn = YES;

static BOOL FakeBuiltIn(id self, SEL _cmd)
{
  return jackIsBuiltIn;
}

static void RunUntil(double seconds, BOOL (^done)(void))
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while (!done() && [until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
      beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

static void SelectKind(NSPopUpButton *popup, NSInteger kind)
{
  [popup selectItemAtIndex: [popup indexOfItemWithTag: kind]];
}

static void Record(VECapturePanel *panel, double seconds)
{
  [panel toggleRecording: nil];
  RunUntil(10.0, ^{
    return (BOOL)([panel capture].state == VECaptureStateRecording); });
  RunUntil(seconds, ^{ return NO; });
}

static void StopAndWait(VECapturePanel *panel, VideoDocument *document)
{
  NSUInteger before = [document.project.assets count];
  [panel toggleRecording: nil];
  RunUntil(20.0, ^{
    return (BOOL)(![panel isRecording]
                  && [document.project.assets count] > before); });
}

static void CheckPlaces(void)
{
  NSArray *one = @[ [NSValue valueWithRect: NSMakeRect(0, 0, 1000, 800)] ];
  NSRect area = NSMakeRect(100, 100, 400, 300);
  NSRect place = [VECaptureControl placeForSize: NSMakeSize(300, 40)
                                         beside: area monitors: one];
  PASS(NSMinY(place) >= 400 && !NSIntersectsRect(place, area),
       "the control stands below the area (%s)",
       [NSStringFromRect(place) UTF8String]);
  area = NSMakeRect(0, 100, 1000, 700);
  place = [VECaptureControl placeForSize: NSMakeSize(300, 40) beside: area
                                monitors: one];
  PASS(NSMaxY(place) <= 100 && NSMinY(place) >= 0,
       "or above it when there is no room below");
  area = NSMakeRect(0, 0, 1000, 800);
  PASS(NSIsEmptyRect([VECaptureControl placeForSize: NSMakeSize(300, 40)
                                             beside: area monitors: one]),
       "nowhere when the whole screen is recorded");
  NSArray *two = [one arrayByAddingObject:
    [NSValue valueWithRect: NSMakeRect(1000, 0, 800, 600)]];
  place = [VECaptureControl placeForSize: NSMakeSize(300, 40) beside: area
                                monitors: two];
  PASS(NSMinX(place) >= 1000, "or on the other monitor");
}

static void CheckShortcuts(void)
{
  VEShortcut *stop = [VECaptureController stopShortcut];
  PASS_EQUAL([stop notation], @"\u2303\u2318\u238B",
             "the shortcut that stops is written with the menu's symbols");
  PASS_EQUAL([[VEShortcut shortcutFromString: [stop stringValue]] notation],
             [stop notation], "and read back from the preferences");
  PASS([VEShortcut shortcutFromString: @"shift+a"] == nil
       && [VEShortcut shortcutFromString: @"a"] == nil
       && [VEShortcut shortcutFromString: @"F9"] != nil,
       "nothing that is needed for typing can be one");
  VEGlobalShortcuts *first =
    [[VEGlobalShortcuts alloc] initWithTarget: nil];
  VEGlobalShortcuts *second =
    [[VEGlobalShortcuts alloc] initWithTarget: nil];
  PASS([first registerShortcut: stop action: @selector(description)],
       "it can be registered");
  PASS(![second registerShortcut: stop action: @selector(description)],
       "but not when another application has it");
  [first unregisterAll];
  PASS([second registerShortcut: stop action: @selector(description)],
       "only after that one gave it back");
  [first release];
  [second release];
}

static VETrack *TrackOf(VETimeline *timeline, VEMediaAsset *asset)
{
  for (VETrack *track in timeline.tracks)
    for (VEClip *clip in track.clips)
      if ([clip.assetID isEqual: asset.uniqueID])
        return track;
  return nil;
}

/* The whole screen with voice and computer sound into an empty film. */
static void CheckRecording(VideoDocument *document, VECapturePanel *panel)
{
  VETimeline *timeline = document.project.timeline;
  [panel showForDocument: document];
  SelectKind([panel sourcePopup], VECaptureKindScreen);
  [[panel microphonePopup] selectItemAtIndex: 1];
  [[panel computerSoundCheckbox] setState: NSOnState];
  NSString *hint = [panel hint];
  PASS([hint rangeOfString:
          [[VECaptureController stopShortcut] notation]].length > 0
       && [hint rangeOfString:
             [[VECaptureController pauseShortcut] notation]].length > 0,
       "both shortcuts are named before one needs them (%s)",
       [hint UTF8String]);
  [[panel microphonePopup] selectItemAtIndex: 0];
  [NSApp sendAction: [[panel microphonePopup] action]
                 to: [[panel microphonePopup] target]
               from: [panel microphonePopup]];
  PASS_EQUAL([panel levelMeter].message, @"Choose a microphone",
             "and without one it is said what to do");
  [[panel window] makeKeyAndOrderFront: nil];
  [NSApp sendEvent: [NSEvent keyEventWithType: NSKeyDown
    location: NSZeroPoint modifierFlags: 0 timestamp: 0
    windowNumber: [[panel window] windowNumber] context: nil
    characters: @"\033" charactersIgnoringModifiers: @"\033"
    isARepeat: NO keyCode: 9]];
  PASS(![[panel window] isVisible], "Escape closes the window (%s)",
       [[[[panel window] firstResponder] description] UTF8String]);
  [panel showForDocument: document];
  PASS([[panel microphonePopup] indexOfSelectedItem] == 0,
       "the last choice is there again");
  [[panel microphonePopup] selectItemAtIndex: 1];
  PASS(![[panel enhanceVoiceCheckbox] state],
       "a voice is left as it is unless one asks for it");
  [[panel enhanceVoiceCheckbox] setState: NSOnState];
  [[panel countdownPopup] selectItemWithTag: 0];
  [NSApp sendAction: [[panel microphonePopup] action]
                 to: [[panel microphonePopup] target]
               from: [panel microphonePopup]];
  RunUntil(5.0, ^{ return (BOOL)([panel levelMeter].lit > 0.3); });
  PASS([panel levelMeter].lit > 0.3 && [panel levelMeter].message == nil
       && ![panel isRecording],
       "the level moves before the recording starts (%.2f)",
       [panel levelMeter].lit);

  NSUInteger tracks = [timeline.tracks count];
  int width = document.project.settings.width;
  [panel toggleRecording: nil];
  PASS([panel isRecording] && ![[panel window] isVisible],
       "VideoEdit gets out of the way");
  RunUntil(10.0, ^{
    return (BOOL)([panel capture].state == VECaptureStateRecording); });
  PASS([panel capture].state == VECaptureStateRecording,
       "recording starts");
  NSString *events = [[[[panel capture] session] liveEventsPath] retain];
  RunUntil(1.0, ^{ return NO; });
  /* Two shortcuts as the recorder writes them. */
  NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath: events];
  [file seekToEndOfFile];
  for (NSString *key in @[ @"s", @"z" ])
    {
      VEInputEvent *event = [[VEInputEvent new] autorelease];
      event.key = key;
      event.modifiers = VEKeyModifierCommand;
      event.time = [[NSDate date] timeIntervalSince1970];
      [file writeData: [[[event line] stringByAppendingString: @"\n"]
                         dataUsingEncoding: NSUTF8StringEncoding]];
      RunUntil(0.6, ^{ return NO; });
    }
  [events release];
  [[panel capture] togglePause: nil];
  double paused = [panel capture].session.elapsed;
  RunUntil(1.0, ^{ return NO; });
  PASS(fabs([panel capture].session.elapsed - paused) < 0.01,
       "the time stands still during a pause");
  VECaptureMessage *message = [[panel capture] valueForKey: @"_message"];
  PASS([message isVisible], "and the screen says that nothing is recorded");
  [[panel capture] togglePause: nil];
  PASS(![message isVisible], "but not when it goes on");
  RunUntil(10.0, ^{
    return (BOOL)([panel capture].state == VECaptureStateRecording); });
  RunUntil(1.0, ^{ return NO; });
  StopAndWait(panel, document);

  PASS(![panel isRecording] && [document.project.assets count] == 3,
       "picture, voice and computer sound are in the library (%lu)",
       (unsigned long)[document.project.assets count]);
  VEClip *film = [timeline.mainTrack.clips firstObject];
  PASS([timeline.mainTrack.clips count] == 1 && film.timelineStart == 0.0
       && film.timelineDuration > 2.5, "the picture is in the film (%.2f s)",
       film.timelineDuration);
  NSMutableSet *used = [NSMutableSet set];
  for (VEMediaAsset *asset in document.project.assets)
    {
      VETrack *track = TrackOf(timeline, asset);
      [used addObject: track ?: (id)@"none"];
      VEClip *clip = [track.clips firstObject];
      if (asset.mediaType == VEMediaTypeAudio)
        PASS(track.kind == VETrackKindMusic
             && clip.timelineStart == film.timelineStart
             && fabs(clip.timelineEnd - film.timelineEnd) < 0.05,
             "%s lies exactly under it (%.3f to %.3f)",
             [asset.name UTF8String], clip.timelineStart, clip.timelineEnd);
    }
  PASS([used count] == 3, "on tracks of their own");
  VETimelineView *view = [document.timelineController timelineView];
  PASS([document.timelineController playheadTime] == film.timelineStart
       && [[view selectedClips] isEqualToArray: @[ film ]],
       "the recording is selected with the playhead at its beginning");
  [panel showForDocument: document];
  PASS([[panel valueForKey: @"placeInFilm"] doubleValue] == film.timelineEnd,
       "so the next recording follows it");
  for (VEMediaAsset *asset in document.project.assets)
    if (asset.mediaType == VEMediaTypeAudio)
      {
        VEClip *clip = [TrackOf(timeline, asset).clips firstObject];
        BOOL isVoice = [asset.name hasPrefix: _(@"Voice")];
        PASS(clip.enhancesVoice == isVoice, "%s is %senhanced",
             [asset.name UTF8String], isVoice ? "" : "not ");
      }
  NSMutableArray *captions = [NSMutableArray array];
  VETrack *titles = nil;
  for (VETrack *track in timeline.tracks)
    for (VEClip *clip in track.clips)
      if ([clip isKeystrokeCaption])
        {
          titles = track;
          [captions addObject: clip.titlePayload[VETitleTextKey]];
        }
  PASS_EQUAL(captions, (@[ @"\u2318S", @"\u2318Z" ]),
             "the shortcuts are titles");
  NSRect seen = [view visibleRect];
  CGFloat top = [view.layout yForTrack: titles];
  PASS(top >= NSMinY(seen) - 1.0
       && top + [view.layout rowHeightForTrack: titles]
            <= NSMaxY(seen) + 1.0,
       "their track is in sight (%g of %g to %g)", top, NSMinY(seen),
       NSMaxY(seen));
  PASS(titles != [timeline trackForKind: VETrackKindTitles],
       "on a track of titles of their own");
  VEProjectSettings *settings = document.project.settings;
  NSSize screen = [[NSScreen mainScreen] frame].size;
  PASS(settings.width == (int)screen.width
       && settings.height == (int)screen.height
       && fabs(settings.fps - 30.0) < 0.01,
       "an empty film takes size and rate of the recording (%d x %d, %g)",
       settings.width, settings.height, settings.fps);

  [document.commandStack undo];
  PASS([[timeline allClips] count] == 0
       && [document.project.assets count] == 0
       && [timeline.tracks count] == tracks
       && document.project.settings.width == width,
       "one undo takes all of it out again");
  [document.commandStack redo];
  PASS([[timeline allClips] count] == 5
       && [document.project.assets count] == 3
       && document.project.settings.width == (int)screen.width,
       "and redo brings it back");
  [document.commandStack undo];
}

/* How much of the middle of the picture is white, as the numbers are. */
static double WhiteAt(NSString *path, double time)
{
  NSString *command = [NSString stringWithFormat:
    @"ffmpeg -v error -ss %.3f -i '%@' -frames:v 1 -vf "
    @"crop=160:160,format=gray -f rawvideo -", time, path];
  FILE *pipe = popen([command UTF8String], "r");
  int white = 0, all = 0, value;
  while ((value = fgetc(pipe)) != EOF)
    {
      all++;
      if (value > 180)
        white++;
    }
  pclose(pipe);
  return all == 0 ? -1.0 : (double)white / all;
}

/* A machine that is too busy to take the number off the screen in time. */
static void CheckLateCountdown(VideoDocument *document, VECapturePanel *panel)
{
  VETimeline *timeline = document.project.timeline;
  [panel showForDocument: document];
  SelectKind([panel sourcePopup], VECaptureKindScreen);
  [[panel microphonePopup] selectItemAtIndex: 1];
  [[panel countdownPopup] selectItemWithTag: 3];
  [panel toggleRecording: nil];
  RunUntil(5.0, ^{ return (BOOL)([panel capture].session.elapsed > -0.55
                                 && [panel capture].session.partStart > 0); });
  [NSThread sleepForTimeInterval: 1.2];
  RunUntil(10.0, ^{
    return (BOOL)([panel capture].state == VECaptureStateRecording); });
  RunUntil(2.0, ^{ return NO; });
  StopAndWait(panel, document);
  VEClip *film = [timeline.mainTrack.clips firstObject];
  NSString *path = [[document.project assetWithID: film.assetID].fileURL path];
  double before = WhiteAt(path, 0.1);
  double after = WhiteAt(path, film.sourceIn);
  /* The pointer is there all the time. */
  double pointer = WhiteAt(path, film.sourceOut - 0.2);
  PASS(before > 0.01, "the number is in the file (%.3f)", before);
  PASS(film.sourceIn > 0.3 && fabs(after - pointer) < 1e-3,
       "but the film begins after it (%.2f s, %.3f, later %.3f)",
       film.sourceIn, after, pointer);
  VEClip *voice = [[timeline trackForKind: VETrackKindMusic].clips firstObject];
  PASS(voice.sourceIn == film.sourceIn
       && voice.timelineStart == film.timelineStart,
       "and the voice with it");
  [document.commandStack undo];
}

static NSRect PictureOnScreen(VideoDocument *document)
{
  NSView *view = [document.viewerController view];
  NSRect rect = [view convertRect: [view bounds] toView: nil];
  rect.origin = [[view window] convertBaseToScreen: rect.origin];
  return rect;
}

static void CheckVoiceOver(VideoDocument *document, VECapturePanel *panel)
{
  /* A film with music under all of it. */
  VETimeline *timeline = document.project.timeline;
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = @"music.wav";
  asset.mediaType = VEMediaTypeAudio;
  asset.durationSeconds = 20.0;
  [document.project addAsset: asset];
  [document.mediaLibraryController addAssetsToTimeline: @[ asset ]];
  VETrack *music = [timeline trackForKind: VETrackKindMusic];
  NSUInteger tracks = [timeline.tracks count];
  NSUInteger assets = [document.project.assets count];
  [document.timelineController setPlayheadTime: 4.0];

  [[panel microphonePopup] selectItemAtIndex: 0];
  [panel showVoiceOverForDocument: document];
  PASS([[[panel sourcePopup] selectedItem] tag] == VECaptureKindAudio
       && [[[panel microphonePopup] selectedItem] representedObject] != nil
       && ![[panel sourcePopup] isEnabled]
       && ![[panel computerSoundCheckbox] state],
       "a voice-over starts with the microphone and no screen");
  PASS([[panel sourcePopup] superview] == nil
       && [[panel microphonePopup] superview] != nil,
       "what it does not need is not shown");
  PASS(!NSIntersectsRect([[panel window] frame], PictureOnScreen(document)),
       "the panel does not cover the film");
  PASS([[panel enhanceVoiceCheckbox] state]
       && [[panel enhanceVoiceCheckbox] superview] != nil,
       "Enhance Voice is remembered");
  Record(panel, 1.5);
  PASS([[panel window] isVisible], "the panel stays, it is not recorded");
  [[panel window] keyDown: [NSEvent keyEventWithType: NSKeyDown
    location: NSZeroPoint modifierFlags: 0 timestamp: 0
    windowNumber: [[panel window] windowNumber] context: nil
    characters: @"\033" charactersIgnoringModifiers: @"\033"
    isARepeat: NO keyCode: 9]];
  PASS([[panel window] isVisible] && [panel isRecording],
       "also when Escape is pressed");
  PASS([document.viewerController isPlaying],
       "the film plays, so that one can speak to it");
  StopAndWait(panel, document);

  PASS(![document.viewerController isPlaying]
       && [document.timelineController playheadTime] == 4.0,
       "and stops with the recording, which can be played at once (%g)",
       [document.timelineController playheadTime]);
  VETrack *voice = nil;
  for (VETrack *track in timeline.tracks)
    if (track.kind == VETrackKindMusic && track != music
        && [track.clips count] > 0)
      voice = track;
  VEClip *clip = [voice.clips firstObject];
  PASS([music.clips count] == 1 && [timeline.tracks count] == tracks + 1
       && clip != nil, "it goes on a sound track of its own beside the music");
  PASS(clip.enhancesVoice, "it is enhanced");
  PASS(fabs(clip.timelineStart - 4.0) < 1e-6
       && fabs(clip.timelineDuration - 1.6) < 0.3,
       "where the playhead was when it began (%g, %g s)",
       clip.timelineStart, clip.timelineDuration);
  [document.commandStack undo];
  PASS([timeline.tracks count] == tracks
       && [document.project.assets count] == assets,
       "one undo takes it out again");
  [document.commandStack redo];
  PASS([timeline.allClips count] == 2, "and redo brings it back");
}

/* FFmpeg dies in the middle of a recording. */
static void CheckFailure(VideoDocument *document, VECapturePanel *panel)
{
  [panel showForDocument: document];
  SelectKind([panel sourcePopup], VECaptureKindScreen);
  [[panel microphonePopup] selectItemAtIndex: 0];
  [[panel computerSoundCheckbox] setState: NSOffState];
  Record(panel, 2.5);
  NSUInteger before = [document.project.assets count];
  expectsProblem = YES;
  problems = 0;
  /* Only the FFmpeg that writes into the folder of this very test. */
  system([[NSString stringWithFormat: @"pkill -9 -f '^[^ ]*ffmpeg .*/%@/'",
            [panel.folder lastPathComponent]] UTF8String]);
  RunUntil(20.0, ^{
    return (BOOL)(![panel isRecording]
                  && [document.project.assets count] > before
                  && problems > 0); });
  expectsProblem = NO;
  PASS(problems == 1 && [document.project.assets count] == before + 1,
       "a recorder that is killed leaves what it had, and that is said");
  PASS([[(NSWindowController *)[[document windowControllers] lastObject]
          window] isVisible],
       "and VideoEdit is back");
}

/* A device that can be opened and then says nothing at all. */
static void CheckDeadMicrophone(VideoDocument *document, VECapturePanel *panel)
{
  NSString *pipe = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-dead-%d", (int)getpid()]];
  mkfifo([pipe fileSystemRepresentation], 0600);
  int held = open([pipe fileSystemRepresentation], O_RDWR);
  deadMicrophone = pipe;
  NSUInteger before = [document.project.assets count];
  [panel showForDocument: document];
  SelectKind([panel sourcePopup], VECaptureKindScreen);
  [[panel microphonePopup] selectItemAtIndex: 1];
  expectsProblem = YES;
  problems = 0;
  [panel toggleRecording: nil];
  RunUntil(30.0, ^{ return (BOOL)(![panel isRecording]); });
  RunUntil(1.0, ^{ return (BOOL)(problems > 0); });
  expectsProblem = NO;
  PASS(problems == 1 && ![panel isRecording]
       && [document.project.assets count] == before,
       "a microphone that sends nothing is named after some seconds, not "
       "when all has been said");
  deadMicrophone = nil;
  close(held);
  unlink([pipe fileSystemRepresentation]);
}

/* An application built with jack=no has to say that it cannot record what
 * the computer plays, where the box for it is. */
static void CheckBuildWithoutJack(VideoDocument *document,
                                  VECapturePanel *panel)
{
  Class sound = object_getClass([VESoundInput class]);
  Replace(sound, @selector(computerSound), (IMP)NoComputerSound);
  jackIsBuiltIn = NO;
  [panel showVoiceOverForDocument: document];
  PASS([panel computerSoundNote] == nil,
       "a voice-over has no box for the computer's sound and no note");
  [panel showForDocument: document];
  NSTextField *note = [panel computerSoundNote];
  NSButton *box = [panel computerSoundCheckbox];
  PASS(![box isEnabled] && ![box state],
       "without JACK in the build the computer's sound cannot be chosen");
  PASS(note != nil && [note window] == [panel window]
       && [[note stringValue] rangeOfString: @"JACK"].location != NSNotFound
       && [[box toolTip] isEqualToString: [note stringValue]],
       "and the window says why (%s)", [[note stringValue] UTF8String]);
  NSRect frame = [note frame];
  NSRect content = [[[panel window] contentView] bounds];
  PASS(NSContainsRect(content, frame) && [[note cell] wraps]
       && NSHeight(frame) >= 3 * 14.0
       && NSMaxY(frame) <= NSMinY([box frame]),
       "the sentence has three lines below the box (%s)",
       [NSStringFromRect(frame) UTF8String]);

  jackIsBuiltIn = YES;
  Replace(sound, @selector(computerSound), (IMP)FakeComputerSound);
  [panel showVoiceOverForDocument: document];
  [panel showForDocument: document];
  PASS([panel computerSoundNote] == nil
       && [[panel computerSoundCheckbox] isEnabled],
       "a build with JACK has no such note");
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  Replace(object_getClass([VEErrorPanel class]),
          @selector(presentMessage:explanation:detail:), (IMP)NoteMessage);
  Replace(object_getClass([VESoundInput class]), @selector(microphones),
          (IMP)FakeMicrophones);
  Replace(object_getClass([VESoundInput class]), @selector(computerSound),
          (IMP)FakeComputerSound);
  /* The checks below are about a build that has JACK. */
  Replace(object_getClass([VEJackLink class]), @selector(isBuiltIn),
          (IMP)FakeBuiltIn);

  CheckPlaces();
  CheckShortcuts();

  VideoDocument *document = [VideoDocument new];
  NSString *storeDir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-capture-ui-%d", (int)getpid()]];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory: storeDir];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];
  [document showWindows];

  NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-captures-%d", (int)getpid()]];
  /* What an earlier run of this test chose. */
  [[NSUserDefaults standardUserDefaults]
    removeObjectForKey: @"VECaptureEnhancesVoice"];
  VECapturePanel *panel = [VECapturePanel sharedPanel];
  panel.folder = folder;
  [panel showForDocument: document];

  NSPopUpButton *sources = [panel sourcePopup];
  PASS([[sources itemAtIndex: 0] tag] == VECaptureKindScreen
       && [sources indexOfItemWithTag: VECaptureKindWindow] > 0
       && [sources indexOfItemWithTag: VECaptureKindArea] > 0
       && [sources indexOfItemWithTag: VECaptureKindAudio] > 0,
       "the screen, a window, an area and sound alone are offered (%s)",
       [[[sources itemTitles] componentsJoinedByString: @", "] UTF8String]);
  PASS_EQUAL([[panel microphonePopup] itemTitles],
             (@[ _(@"No Microphone"), @"Test Headset" ]),
             "microphones have the names people know");
  PASS([[panel frameRatePopup] selectedTag] == 30
       && [[panel countdownPopup] selectedTag] == 3
       && [[panel keysCheckbox] state] && [[panel clicksCheckbox] state]
       && [[panel pointerCheckbox] state],
       "with the usual choices made");

  /* Sound alone needs a sound. */
  SelectKind(sources, VECaptureKindAudio);
  [[panel microphonePopup] selectItemAtIndex: 0];
  [[panel computerSoundCheckbox] setState: NSOffState];
  [panel toggleRecording: nil];
  PASS(![panel isRecording] && [[panel statusText] length] > 0,
       "Audio Only without any sound is refused and the reason is given");

  /* The countdown can be left without a recording. */
  SelectKind(sources, VECaptureKindScreen);
  [[panel countdownPopup] selectItemWithTag: 3];
  [panel toggleRecording: nil];
  RunUntil(2.5, ^{ return NO; });
  PASS([panel capture].state == VECaptureStateCountdown, "it counts down");
  [panel toggleRecording: nil];
  RunUntil(5.0, ^{ return (BOOL)![panel isRecording]; });
  PASS(![panel isRecording] && [[panel window] isVisible]
       && [[[NSFileManager defaultManager]
             contentsOfDirectoryAtPath: folder error: NULL] count] == 0,
       "a countdown that is stopped leaves nothing behind");

  CheckRecording(document, panel);
  CheckLateCountdown(document, panel);
  CheckVoiceOver(document, panel);
  CheckFailure(document, panel);
  CheckDeadMicrophone(document, panel);
  CheckBuildWithoutJack(document, panel);

  [[panel window] performClose: nil];
  [document close];
  [document release];
  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [[NSFileManager defaultManager] removeItemAtPath: storeDir error: NULL];
  [arp release];
  return 0;
}
