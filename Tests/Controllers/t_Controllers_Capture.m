/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* File > Record... records the screen, a camera, or sound alone with no
 * picture, and puts what was recorded into the project's library, like
 * an imported file. Only the isolated test display is recorded here,
 * never a camera or a real sound input (AGENTS.md). Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "VEProject.h"
#import "VECapturePanel.h"
#import "VECaptureSession.h"
#import "VEErrorPanel.h"
#import "MediaLibraryController.h"
#import "TimelineController.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEMediaAsset.h"
#import "VETimeline.h"
#import "VETrack.h"
#import <objc/runtime.h>
#import "VERecoveryStore.h"

@interface VECapturePanel (CaptureTestAccess)
- (NSString *)newRecordingPathForSource:(VECaptureSource *)source;
@end

static id findControl(NSView *view, Class kind)
{
  if ([view isKindOfClass: kind])
    return view;
  for (NSView *sub in [view subviews])
    {
      id found = findControl(sub, kind);
      if (found != nil)
        return found;
    }
  return nil;
}

/* A sound system and a recording that never touch a device of the
 * machine: "recording" writes a second of a tone. */
static NSString *fakeOutput;

/* Keeps the types of the method, which are a part of its name here. */
static void Replace(Class where, SEL name, IMP code)
{
  Method method = class_getInstanceMethod(where, name);
  method_setImplementation(method, code);
}

static void NoteMessage(id self, SEL _cmd, NSString *message, NSString *text,
                        NSString *detail)
{
  PASS(NO, "no error: %s %s", [message UTF8String], [text UTF8String]);
}

static id FakeInputs(id self, SEL _cmd)
{
  return @[ @"pulse" ];
}

static BOOL FakeStart(id self, SEL _cmd, NSError **error)
{
  fakeOutput = [[self output] copy];
  return YES;
}

static BOOL FakeRecording(id self, SEL _cmd)
{
  return fakeOutput != nil;
}

static BOOL FakeStop(id self, SEL _cmd, NSError **error)
{
  system([[NSString stringWithFormat: @"ffmpeg -nostdin -v error -y -f lavfi "
    @"-i sine=d=2 '%@'", fakeOutput] UTF8String]);
  [fakeOutput release];
  fakeOutput = nil;
  return YES;
}

static void CheckVoiceOver(VideoDocument *document, VECapturePanel *panel)
{
  Class session = [VECaptureSession class];
  Replace(object_getClass([VEErrorPanel class]),
          @selector(presentMessage:explanation:detail:),
          (IMP)NoteMessage);
  Replace(object_getClass(session), @selector(availableAudioInputs),
          (IMP)FakeInputs);
  Replace(session, @selector(start:), (IMP)FakeStart);
  Replace(session, @selector(stop:), (IMP)FakeStop);
  Replace(session, @selector(isRecording), (IMP)FakeRecording);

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

  [panel showVoiceOverForDocument: document];
  PASS([[[panel sourcePopup] selectedItem] tag] == VECaptureKindAudio
       && [[[[panel soundPopup] selectedItem] representedObject]
             isEqual: @"pulse"],
       "a voice-over starts with the microphone and no screen");
  [panel toggleRecording: nil];
  [document.timelineController setPlayheadTime: 7.0];
  [panel toggleRecording: nil];
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 20.0];
  while ([document.project.assets count] == assets
         && [until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                             beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];

  VETrack *voice = nil;
  for (VETrack *track in timeline.tracks)
    if (track.kind == VETrackKindMusic && track != music)
      voice = track;
  VEClip *clip = [voice.clips firstObject];
  PASS([music.clips count] == 1 && [timeline.tracks count] == tracks + 1
       && clip != nil, "it goes on a sound track of its own beside the music");
  PASS(fabs(clip.timelineStart - 4.0) < 1e-6
       && fabs((clip.timelineEnd - clip.timelineStart) - 2.0) < 0.2,
       "where the playhead was when it began (%g, %g s)",
       clip.timelineStart, (clip.timelineEnd - clip.timelineStart));
  [document.commandStack undo];
  PASS([timeline.tracks count] == tracks
       && [document.project.assets count] == assets,
       "one undo takes it out again");
  [document.commandStack redo];
  PASS([timeline.allClips count] == 2, "and redo brings it back");
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  NSString *storeDir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-capture-ui-%d", (int)getpid()]];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory: storeDir];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];

  NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-captures-%d", (int)getpid()]];
  VECapturePanel *panel = [VECapturePanel sharedPanel];
  panel.folder = folder;
  [panel showForDocument: document];

  NSView *content = [[panel window] contentView];
  NSPopUpButton *sources = [panel sourcePopup];
  PASS([[sources itemTitles] count] >= 1
       && [[sources itemAtIndex: 0] tag] == 0,
       "the screen is offered to record (%s)",
       [[[sources itemTitles] componentsJoinedByString: @", "] UTF8String]);
  PASS([[[panel soundPopup] itemAtIndex: 0] representedObject] == nil,
       "with no sound as the first choice");
  PASS(findControl(content, [NSButton class]) != nil, "and a button to start");

  /* --- Audio Only: refused without a sound system, named for what it is --- */
  NSInteger audioIndex = -1;
  for (NSInteger i = 0; i < [sources numberOfItems]; i++)
    if ([sources itemAtIndex: i].tag == VECaptureKindAudio)
      audioIndex = i;
  if (audioIndex >= 0)
    {
      [sources selectItemAtIndex: audioIndex];
      [[panel soundPopup] selectItemAtIndex: 0];  // "No Sound"
      [panel toggleRecording: nil];
      PASS(![panel isRecording],
           "Audio Only with no sound system chosen is refused, not"
           " started silently");

      VECaptureSource *audioOnly =
        [[sources itemAtIndex: audioIndex] representedObject];
      NSString *path = [panel newRecordingPathForSource: audioOnly];
      PASS([[path pathExtension] isEqualToString: @"m4a"],
           "an audio-only recording is kept as plain audio, not a film"
           " with nothing in it (%s)", [path UTF8String]);
      PASS([[path lastPathComponent] rangeOfString: _(@"Audio Recording")]
             .location != NSNotFound,
           "and named for what it actually is (%s)",
           [[path lastPathComponent] UTF8String]);
    }

  [sources selectItemAtIndex: 0];
  [[panel soundPopup] selectItemAtIndex: 0];
  [panel toggleRecording: nil];
  PASS([panel isRecording], "recording starts");
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 1.5];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                             beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
  NSUInteger before = [document.project.assets count];
  [panel toggleRecording: nil];
  PASS(![panel isRecording], "and stops");

  /* Importing runs in the background and reports on the main thread. */
  until = [NSDate dateWithTimeIntervalSinceNow: 20.0];
  while ([document.project.assets count] == before
         && [until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                             beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
  PASS([document.project.assets count] == before + 1,
       "what was recorded is in the library");
  NSArray *files = [[NSFileManager defaultManager]
    contentsOfDirectoryAtPath: folder error: NULL];
  PASS([files count] == 1 && [[files[0] pathExtension] isEqualToString: @"mkv"],
       "and kept in the recordings folder (%s)",
       [[files componentsJoinedByString: @", "] UTF8String]);

  CheckVoiceOver(document, panel);

  [[panel window] orderOut: nil];
  [document close];
  [document release];
  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [[NSFileManager defaultManager] removeItemAtPath: storeDir error: NULL];
  [arp release];
  return 0;
}
