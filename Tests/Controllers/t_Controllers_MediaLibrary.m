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
    [document.commandStack redo];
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

  [document close];
  [document release];
  [video release];
  [music release];
  [[NSFileManager defaultManager] removeItemAtPath:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-library-%d", (int)getpid()]] error: NULL];
  [arp release];
  return 0;
}
