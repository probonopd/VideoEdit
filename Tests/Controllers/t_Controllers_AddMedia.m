/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Where media lands when it is added from the viewer (SPEC 10/11/19):
 * pictures follow one another on the storyline, sound goes to the music
 * track at the playhead, where it plays under the film instead of
 * interrupting it. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "TimelineController.h"
#import "ViewerController.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VECommandStack.h"
#import "VERecoveryStore.h"
#include <unistd.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-addmedia-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];

  TimelineController *controller = document.timelineController;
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

  [document.viewerController showAsset: video];
  [controller viewerDidRequestAddToTimeline: document.viewerController];
  PASS([timeline.mainTrack.clips count] == 1,
       "a video goes on the storyline");

  /* A film of its own on the storyline, so the playhead has somewhere to
   * be: the viewer cannot open the asset above, which has no file. */
  VEClip *filler = [VEClip clipWithAssetID: video.uniqueID];
  filler.sourceOut = 5.0;
  [timeline appendClipsToMain: @[ filler ]];
  [filler release];

  [controller setPlayheadTime: 2.0];
  [document.viewerController showAsset: music];
  [controller viewerDidRequestAddToTimeline: document.viewerController];

  VETrack *musicTrack = [timeline trackForKind: VETrackKindMusic];
  PASS([musicTrack.clips count] == 1,
       "sound goes to the music track");
  PASS([timeline.mainTrack.clips count] == 2,
       "and not into the storyline");
  VEClip *placed = [musicTrack.clips firstObject];
  PASS(fabs(placed.timelineStart - 2.0) < 1e-6,
       "at the playhead (%g)", placed.timelineStart);

  [document.commandStack undo];
  PASS([[timeline trackForKind: VETrackKindMusic].clips count] == 0,
       "and adding it can be undone");

  [document close];
  [document release];
  [video release];
  [music release];
  [[NSFileManager defaultManager] removeItemAtPath:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-addmedia-%d", (int)getpid()]] error: NULL];
  [arp release];
  return 0;
}
