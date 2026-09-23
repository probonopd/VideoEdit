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

  [[panel window] orderOut: nil];
  [document close];
  [document release];
  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [[NSFileManager defaultManager] removeItemAtPath: storeDir error: NULL];
  [arp release];
  return 0;
}
