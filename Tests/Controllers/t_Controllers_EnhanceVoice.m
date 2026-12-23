/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Enhance Voice as the user meets it: a switch in the menu and in the
 * inspector, a line that says how far it is, one step to undo, kept in the
 * project, and an export that waits. Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "ExportPanel.h"
#import "InspectorController.h"
#import "MainWindowController+Clips.h"
#import "MainWindowController+Validation.h"
#import "TimelineController+ClipSettings.h"
#import "VEClip.h"
#import "VEClipMenu.h"
#import "VECommandStack.h"
#import "VEInspectorRow.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VEVoiceCache.h"
#import "VEVoiceWait.h"
#import "VEWaveformStore.h"
#import "VideoDocument.h"
#import "VoiceTestSound.h"

@interface ExportPanel (Testing)
- (void)startExport:(id)sender;
- (void)cancelProgress:(id)sender;
- (BOOL)isExporting;
@end

static void run(double seconds)
{
  [[NSRunLoop currentRunLoop]
    runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static BOOL eventually(BOOL (^test)(void))
{
  for (int i = 0; i < 1600; i++)
    {
      if (test())
        return YES;
      run(0.05);
    }
  return NO;
}

static NSMenuItem *itemIn(NSMenu *menu, SEL action)
{
  for (NSMenuItem *item in [menu itemArray])
    {
      NSMenuItem *found = [item submenu] != nil
        ? itemIn([item submenu], action)
        : [item action] == action ? item : nil;
      if (found != nil)
        return found;
    }
  return nil;
}

static void click(InspectorController *inspector, NSString *row, BOOL on)
{
  NSButton *button = [inspector rowNamed: row].button;
  [button setState: on ? NSOnState : NSOffState];
  [button sendAction: [button action] to: [button target]];
  run(0.05);
}

static VideoDocument *newDocument(NSString *directory)
{
  VideoDocument *document = [VideoDocument new];
  document.recoveryStore = [[[VERecoveryStore alloc] initWithDirectory:
    [directory stringByAppendingPathComponent: @"Recovery"]] autorelease];
  return document;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  NSString *directory = [VoiceTestSound directory];
  [VEWaveformStore setCacheBaseDirectory:
    [directory stringByAppendingPathComponent: @"Cache"]];
  VEVoiceCache *cache = [VEVoiceCache sharedCache];
  NSString *model = [[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent: @"../../Voice/VoiceModel/std.rnnn"];
  cache.modelPath = model;
  double levels[3] = { -30.0, -14.0, -28.0 };
  double times[3][2];
  NSString *noisy = [VoiceTestSound addNoiseTo:
    [VoiceTestSound writeSentencesNamed: @"voice.wav" levels: levels
                                  times: times]];
  /* Long enough that something can be seen of the progress. */
  NSString *talk = [directory stringByAppendingPathComponent: @"talk.wav"];
  [VoiceTestSound runFFmpeg: @[ @"-y", @"-stream_loop", @"12", @"-i", noisy,
                                talk ]];

  VideoDocument *document = newDocument(directory);
  [document makeWindowControllers];
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = @"talk";
  asset.fileURL = [NSURL fileURLWithPath: talk];
  asset.mediaType = VEMediaTypeAudio;
  asset.hasAudio = YES;
  asset.durationSeconds = 60.0;
  [document.project addAsset: asset];
  VETimeline *timeline = document.project.timeline;
  NSString *first = nil, *second = nil;
  VETrack *music = [timeline trackForKind: VETrackKindMusic];
  for (int i = 0; i < 2; i++)
    {
      VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
      clip.sourceIn = i * 10.0;
      clip.sourceOut = clip.sourceIn + 10.0;
      clip.timelineStart = i * 10.0;
      [music addClip: clip];
      if (i == 0)
        first = clip.uniqueID;
      else
        second = clip.uniqueID;
    }
#define CLIP(id) [timeline clipWithID: id]

  MainWindowController *window = document.mainWindowController;
  TimelineController *controller = document.timelineController;
  VETimelineView *view = [controller timelineView];
  InspectorController *inspector = document.inspectorController;
  [view reloadData];
  SEL action = @selector(toggleClipVoiceEnhanced:);
  PASS([window reasonAgainstAction: action tag: 0] != nil,
       "without a clip there is no voice to enhance");

  view.selectedClipIDs = @[ first, second ];
  [controller timelineViewDidChangeSelection: view];
  run(0.05);
  NSMenuItem *item = itemIn([VEClipMenu contextMenuWithTarget: window], action);
  PASS(item != nil && [window validateMenuItem: item]
       && [item state] == NSOffState, "the clip's menu offers it");
  [window toggleClipVoiceEnhanced: item];
  run(0.05);
  PASS(CLIP(first).enhancesVoice && CLIP(second).enhancesVoice
       && CLIP(first).voiceSettings != nil, "chosen, it is on for both clips");
  [document.commandStack undo];
  PASS(!CLIP(first).enhancesVoice && !CLIP(second).enhancesVoice
       && ![document.commandStack canUndo], "which is one step to undo");
  [document.commandStack redo];
  [controller refreshAfterModelChange: nil];
  run(0.05);
  [window validateMenuItem: item];
  PASS([item state] == NSOnState, "and has a checkmark");

  VEVoiceRequest *request =
    [VEVoiceRequest requestForClip: CLIP(first) inProject: document.project];
  PASS([cache stateOfRequest: request] == VEVoiceStateRunning,
       "the sound is being made");
  VEInspectorRow *status = [inspector rowNamed: @"voice.status"];
  PASS([[inspector rowNamed: @"enhancesVoice"].button state] == NSOnState
       && [[[inspector rowNamed: @"voice.preset"].popup titleOfSelectedItem]
            isEqualToString: @"Medium"], "the inspector shows switch and preset");
  __block NSMutableSet *said = [NSMutableSet set];
  PASS(eventually(^BOOL {
    [said addObject:
      [[inspector rowNamed: @"voice.status"].labelField stringValue]];
    return [cache stateOfRequest: request] == VEVoiceStateReady;
  }), "it gets ready");
  run(0.1);
  PASS([said count] > 2 && [inspector rowNamed: @"voice.status"] == status,
       "meanwhile the line said how far it is, in %d steps", (int)[said count]);
  PASS_EQUAL([status.labelField stringValue], @"The enhanced voice is ready.",
             "and then that it is ready");

  /* Before and after. */
  click(inspector, @"enhancesVoice", NO);
  PASS(!CLIP(first).enhancesVoice && CLIP(first).voiceSettings != nil
       && [inspector rowNamed: @"voice.preset"] == nil,
       "a click brings the recording back and keeps the settings");
  click(inspector, @"enhancesVoice", YES);
  PASS([[[inspector rowNamed: @"voice.status"].labelField stringValue]
         isEqualToString: @"The enhanced voice is ready."],
       "another one the enhanced voice, at once");

  /* The stages. */
  [inspector setSection: @"sound.voice" open: YES];
  PASS([inspector rowNamed: @"voice.stage.0"].button != nil
       && [[[inspector rowNamed: @"voice.stage.1"].button toolTip] length] > 0,
       "Details names the stages and explains them");
  click(inspector, @"voice.stage.1", NO);
  VEVoiceRequest *without =
    [VEVoiceRequest requestForClip: CLIP(first) inProject: document.project];
  PASS(![without isEqual: request]
       && [cache stateOfRequest: without] == VEVoiceStateRunning,
       "without one of them the sound is another one");
  [document.commandStack undo];
  [controller refreshAfterModelChange: nil];
  run(0.05);
  PASS([[VEVoiceRequest requestForClip: CLIP(first)
                             inProject: document.project] isEqual: request]
       && [cache stateOfRequest: request] == VEVoiceStateReady,
       "undone, the one from before is there");
  eventually(^BOOL {
    return [cache stateOfRequest: without] == VEVoiceStateNone;
  });

  /* Saved and opened again. */
  NSURL *url = [NSURL fileURLWithPath:
    [directory stringByAppendingPathComponent: @"film.veproject"]];
  PASS([document writeToURL: url ofType: VEProjectFileType error: NULL],
       "the film is saved");
  VideoDocument *again = newDocument(directory);
  NSError *error = nil;
  PASS([again readFromURL: url ofType: VEProjectFileType error: &error],
       "and opened");
  VEClip *read = [again.project.timeline clipWithID: first];
  PASS(read.enhancesVoice
       && [cache stateOfRequest: [VEVoiceRequest requestForClip: read
                                     inProject: again.project]]
            == VEVoiceStateReady, "with its enhanced voice");

  /* An export waits. */
  [[NSFileManager defaultManager]
    removeItemAtPath: [cache pathOfRequest: request] error: NULL];
  ExportPanel *panel = [ExportPanel sharedPanel];
  panel.project = again.project;
  panel.suggestedName = @"Film";
  [panel showExportPanel];
  NSString *film = [directory stringByAppendingPathComponent: @"film.mp4"];
  [[panel valueForKey: @"outputPathField"] setStringValue: film];
  NSTextField *label = [panel valueForKey: @"progressLabel"];
  [panel startExport: nil];
  run(0.3);
  label = [panel valueForKey: @"progressLabel"];
  PASS([panel isExporting]
       && [[label stringValue] hasPrefix: @"Preparing voices"],
       "an export waits for the voices and says so: %s",
       [[label stringValue] UTF8String]);
  [panel cancelProgress: nil];
  PASS(![panel isExporting]
       && ![[NSFileManager defaultManager] fileExistsAtPath: film],
       "it can be canceled then");
  [[panel valueForKey: @"outputPathField"] setStringValue: film];
  [panel startExport: nil];
  PASS(eventually(^BOOL { return ![panel isExporting]; })
       && [[label stringValue] isEqualToString: @"Export Complete!"],
       "or goes on to the finished film");
  /* The film has the first twenty seconds of it. */
  NSString *part = [directory stringByAppendingPathComponent: @"part.wav"];
  [VoiceTestSound runFFmpeg: @[ @"-y", @"-t", @"20", @"-i",
                                [cache pathOfRequest: request], part ]];
  double loudness = [VoiceTestSound loudnessOfFile: film];
  double wanted = [VoiceTestSound loudnessOfFile: part];
  PASS(fabs(loudness - wanted) < 1.0,
       "which is as loud as the enhanced voice (%.1f LUFS, %.1f)", loudness,
       wanted);

  /* What cannot be made ends an export with a reason. */
  cache.modelPath = [directory stringByAppendingPathComponent: @"none"];
  [[NSFileManager defaultManager]
    removeItemAtPath: [cache pathOfRequest: request] error: NULL];
  __block NSError *failure = nil;
  __block BOOL ended = NO;
  VEVoiceWait *wait = [[VEVoiceWait alloc] initWithProject: again.project
    progress: ^(double progress) { (void)progress; }
    completion: ^(NSError *why) {
      failure = [why retain];
      ended = YES;
    }];
  [wait start];
  PASS(eventually(^BOOL { return ended; }) && failure != nil,
       "a voice that cannot be made is an error: %s",
       [[failure localizedDescription] UTF8String]);
  [wait release];
  [failure release];
  [again close];
  [again release];

  /* A film that is closed needs nothing any more. */
  cache.modelPath = model;
  [document.commandStack undo];
  [document.commandStack redo];
  click(inspector, @"enhancesVoice", NO);
  click(inspector, @"enhancesVoice", YES);
  run(0.1);
  PASS([cache stateOfRequest: request] == VEVoiceStateRunning,
       "a lost file is made again");
  [document close];
  PASS(eventually(^BOOL {
    return [cache stateOfRequest: request] == VEVoiceStateNone;
  }), "until the film is closed");
  run(0.1);

  [document release];
  [VoiceTestSound removeDirectory];
  [arp release];
  return 0;
}
