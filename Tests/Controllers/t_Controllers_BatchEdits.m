/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Commands that work on a whole selection - trimming several clips at
 * once, giving them the same duration, labelling them with a colour -
 * are one thing the user did, so they are one thing to undo, and they
 * count as a change like every other edit. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "TimelineController.h"
#import "VETimelineView.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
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
      [NSString stringWithFormat: @"ve-batch-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];

  TimelineController *controller = document.timelineController;
  VETimeline *timeline = document.project.timeline;
  VETimelineView *view = [controller timelineView];

  NSMutableArray<NSString *> *ids = [NSMutableArray array];
  double lengths[2] = { 4.0, 6.0 };
  for (int i = 0; i < 2; i++)
    {
      VEClip *clip = [VEClip clipWithAssetID: @"asset"];
      clip.sourceIn = 1.0;
      clip.sourceOut = 1.0 + lengths[i];
      [timeline appendClipsToMain: @[ clip ]];
      [ids addObject: clip.uniqueID];
      [clip release];
    }
  [view reloadData];
  view.selectedClipIDs = ids;

  /* --- trimming the selection --- */
  [controller trimSelectedClipsBy: 0.5];
  VEClip *first = [timeline clipWithID: ids[0]];
  PASS(fabs(first.sourceIn - 1.5) < 1e-9,
       "every selected clip is trimmed (%g)", first.sourceIn);
  PASS([document isDocumentEdited], "which counts as a change");
  [document.commandStack undo];
  PASS(fabs([timeline clipWithID: ids[0]].sourceIn - 1.0) < 1e-9
       && fabs([timeline clipWithID: ids[1]].sourceIn - 1.0) < 1e-9,
       "and one undo takes the whole trim back");

  /* --- the same duration for all of them --- */
  [controller matchDurationsForSelectedClips];
  PASS(fabs([[timeline clipWithID: ids[1]] timelineDuration]
            - [[timeline clipWithID: ids[0]] timelineDuration]) < 1e-9,
       "the clips are given the same duration");
  [document.commandStack undo];
  PASS(fabs([[timeline clipWithID: ids[1]] timelineDuration] - 6.0) < 1e-9,
       "and one undo gives them their own back (%g)",
       [[timeline clipWithID: ids[1]] timelineDuration]);

  /* --- labelling --- */
  [controller setLabelColorHex: @"FF0000" onSelectedClips: YES];
  PASS_EQUAL([timeline clipWithID: ids[0]].colorLabelHex, @"FF0000",
             "the selection is labelled");
  [document.commandStack undo];
  PASS([timeline clipWithID: ids[0]].colorLabelHex == nil,
       "and the label can be taken off again");

  /* --- muting a track is part of the project --- */
  {
    [document updateChangeCount: NSChangeCleared];
    [document setDirty: NO];
    VETrack *music = [timeline trackForKind: VETrackKindMusic];
    [view toggleMuteForTrack: music];
    PASS(music.muted == YES, "a track can be muted from the timeline");
    PASS([document isDocumentEdited],
         "and the project knows it has something to save");
  }

  [document close];
  [document release];
  [[NSFileManager defaultManager] removeItemAtPath:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-batch-%d", (int)getpid()]] error: NULL];
  [arp release];
  return 0;
}
