/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Taking media out of a project or renaming it is an edit like any other:
 * it has to be undoable and count as an unsaved change, or a file thrown
 * out by accident takes the clips that used it with it for good. Adding
 * media from the browser puts sound under the film and pictures on the
 * storyline, like adding from the viewer does. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "MediaLibraryController.h"
#import "TimelineController.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VECommandStack.h"
#import "VERecoveryStore.h"
#import "VEMediaBrowserView.h"
#import "VEErrorPanel.h"
#include <unistd.h>

/* Answers for the user whether a large folder is meant. */
@interface AskedLibrary : MediaLibraryController
{
@public
  BOOL answer;
  NSUInteger askedAbout;
}
@end

@implementation AskedLibrary
- (BOOL)confirmImportOfCount:(NSUInteger)count from:(NSString *)folder
{
  askedAbout = count;
  return answer;
}
@end

static void RunFor(double seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-library-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];

  MediaLibraryController *library = document.mediaLibraryController;
  VETimeline *timeline = document.project.timeline;

  VEMediaAsset *video = [VEMediaAsset new];
  video.name = @"clip.mp4";
  video.mediaType = VEMediaTypeVideo;
  video.durationSeconds = 5.0;
  [document.project addAsset: video];

  VEMediaAsset *music = [VEMediaAsset new];
  music.name = @"music.wav";
  music.mediaType = VEMediaTypeAudio;
  music.hasAudio = YES;
  music.durationSeconds = 6.0;
  [document.project addAsset: music];

  /* --- adding from the browser --- */
  [library addAssetsToTimeline: @[ video ]];
  PASS([timeline.mainTrack.clips count] == 1,
       "a picture goes on the storyline");

  [document.timelineController setPlayheadTime: 1.0];
  [library addAssetsToTimeline: @[ music ]];
  VETrack *musicTrack = [timeline trackForKind: VETrackKindMusic];
  PASS([musicTrack.clips count] == 1 && [timeline.mainTrack.clips count] == 1,
       "and sound under it, on the music track");
  PASS(fabs([[musicTrack.clips firstObject] timelineStart] - 1.0) < 1e-6,
       "at the playhead");

  /* --- importing --- */
  {
    VEMediaAsset *imported = [[VEMediaAsset new] autorelease];
    imported.name = @"new.mp4";
    imported.mediaType = VEMediaTypeVideo;
    imported.durationSeconds = 2.0;
    NSUInteger before = [document.project.assets count];
    [library addImportedAssets: @[ imported ]];
    PASS([document.project.assets count] == before + 1,
         "imported media reaches the library");
    PASS([document isDocumentEdited],
         "and the project has something to save");
    [document.commandStack undo];
    PASS([document.project.assets count] == before,
         "an import can be undone");
    [[library browserView] selectAssets: @[ imported ]];
    PASS([[[library browserView] selectedAssets] count] == 0,
         "and is gone from the library view as well");
    [document.commandStack redo];
    [[library browserView] selectAssets: @[ imported ]];
    PASS([[[library browserView] selectedAssets] count] == 1,
         "until it is done again");
    PASS([document.project.assets count] == before + 1,
         "and done again");
  }

  /* --- renaming --- */
  [library renameAsset: video to: @"beach.mp4"];
  PASS_EQUAL(video.name, @"beach.mp4", "an asset can be renamed");
  PASS([document isDocumentEdited], "which counts as a change");
  [document.commandStack undo];
  PASS_EQUAL(video.name, @"clip.mp4", "and the old name comes back");

  /* --- removing --- */
  /* Media that no clip uses goes without a question. */
  VEMediaAsset *unused = [[VEMediaAsset new] autorelease];
  unused.name = @"spare.mp4";
  unused.mediaType = VEMediaTypeVideo;
  unused.durationSeconds = 1.0;
  [document.project addAsset: unused];
  PASS([[library clipsUsingAssets: @[ unused ]] count] == 0,
       "media nothing uses is used by no clip");
  NSUInteger before = [document.project.assets count];
  [library removeAssets: @[ unused ]];
  PASS([document.project.assets count] == before - 1,
       "and can be taken out of the project");
  [document.commandStack undo];
  PASS([document.project.assets count] == before,
       "undo brings it back");

  /* Media that is in use names the clips that would go with it, so the
   * library can ask before it takes them (SPEC 6). */
  NSArray<VEClip *> *dependents = [library clipsUsingAssets: @[ music ]];
  PASS([dependents count] == 1,
       "media that is in use names the clips that use it (%lu)",
       (unsigned long)[dependents count]);

  /* --- what the browser tells --- */
  VEMediaBrowserView *browser = [library browserView];
  PASS([[browser toolTipForAsset: music] rangeOfString: @"Used"].location
         != NSNotFound,
       "media in the film says so");
  VEMediaAsset *idle = [[VEMediaAsset new] autorelease];
  idle.name = @"idle.wav";
  idle.mediaType = VEMediaTypeAudio;
  idle.durationSeconds = 3.0;
  [library addImportedAssets: @[ idle ]];
  PASS([[browser toolTipForAsset: idle] rangeOfString: @"Not used"].location
         != NSNotFound,
       "media that waits for its use as well");
  [library addAssetsToTimeline: @[ idle ]];
  PASS([[browser toolTipForAsset: idle] rangeOfString: @"Not used"].location
         == NSNotFound,
       "until it is added");
  [document.commandStack undo];
  PASS([[browser toolTipForAsset: idle] rangeOfString: @"Not used"].location
         != NSNotFound,
       "and again when that is undone");

  /* --- real files: once each, and progress while they are read --- */
  NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-import-%d", (int)getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath: folder
    withIntermediateDirectories: YES attributes: nil error: NULL];
  system([[NSString stringWithFormat:
    @"cd '%@' && for n in 1 2 3; do ffmpeg -nostdin -v error -y -f lavfi "
    @"-i sine=d=1 s$n.wav; done", folder] UTF8String]);
  before = [document.project.assets count];
  [library importFiles: @[ [NSURL fileURLWithPath: folder] ]];
  NSString *seen = nil;
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 30.0];
  while ([document.project.assets count] == before
         && [deadline timeIntervalSinceNow] > 0.0)
    {
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
        beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
      if (seen == nil && [browser activityText] != nil)
        seen = [[[browser activityText] copy] autorelease];
    }
  PASS([document.project.assets count] == before + 3,
       "a folder is imported");
  PASS([seen rangeOfString: @"of 3"].location != NSNotFound,
       "the browser says how far it is (%s)", [seen UTF8String]);
  PASS([browser activityText] == nil, "and nothing any more at the end");

  [library importFiles: @[ [NSURL fileURLWithPath:
    [folder stringByAppendingPathComponent: @"s2.wav"]] ]];
  PASS([document.project.assets count] == before + 3
       && [[[[browser selectedAssets] firstObject] name]
            isEqual: @"s2.wav"],
       "a file that is there already is shown, not added twice");

  /* A large folder may not be the one that was meant. */
  system([[NSString stringWithFormat:
    @"mkdir '%@/many' && cd '%@/many' && for n in $(seq 25); do "
    @"cp ../s1.wav m$n.wav; done", folder, folder] UTF8String]);
  AskedLibrary *asked = [[AskedLibrary new] autorelease];
  asked.document = document;
  NSURL *many = [NSURL fileURLWithPath:
    [folder stringByAppendingPathComponent: @"many"]];
  before = [document.project.assets count];
  [asked importFiles: @[ many ]];
  PASS(asked->askedAbout == 0, "nothing is asked while the file dialog may "
       "still be closing");
  RunFor(0.5);
  PASS(asked->askedAbout == 25, "before 25 files are imported the user is "
       "asked (%lu)", (unsigned long)asked->askedAbout);
  RunFor(2.0);
  PASS([document.project.assets count] == before, "and No means no");
  asked->answer = YES;
  asked->askedAbout = 0;
  [asked importFiles: @[ [NSURL fileURLWithPath:
    [folder stringByAppendingPathComponent: @"s1.wav"]] ]];
  RunFor(0.5);
  PASS(asked->askedAbout == 0, "a file chosen by itself is not asked about");
  asked.document = nil;

  /* A project may be closed while files are still being read. */
  system([[NSString stringWithFormat: @"cp '%@/s1.wav' '%@/s4.wav'",
    folder, folder] UTF8String]);
  [library importFiles: @[ [NSURL fileURLWithPath:
    [folder stringByAppendingPathComponent: @"s4.wav"]] ]];

  [document close];
  [document release];
  deadline = [NSDate dateWithTimeIntervalSinceNow: 2.0];
  while ([deadline timeIntervalSinceNow] > 0.0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
      beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  PASS(YES, "a project can be closed during an import");
  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [video release];
  [music release];
  [[NSFileManager defaultManager] removeItemAtPath:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-library-%d", (int)getpid()]] error: NULL];
  [arp release];
  return 0;
}
