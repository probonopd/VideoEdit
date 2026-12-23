/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A clip pasted into another project brings its media along, in one undo
 * step; media the other project has already is used, not added again. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "TimelineController.h"
#import "VETimelineView.h"
#import "VETimelinePasteboard.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VERecoveryStore.h"
#include <unistd.h>

static NSString *Temporary(void)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-pasteacross-%d", (int)getpid()]];
}

static VideoDocument *NewDocument(void)
{
  VideoDocument *document = [VideoDocument new];
  document.recoveryStore = [[[VERecoveryStore alloc]
    initWithDirectory: Temporary()] autorelease];
  [document makeWindowControllers];
  return document;
}

static VEMediaAsset *AddAsset(VideoDocument *document, NSString *name,
                              VEMediaType type)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = name;
  asset.fileURL = [NSURL fileURLWithPath:
    [Temporary() stringByAppendingPathComponent: name]];
  asset.mediaType = type;
  asset.durationSeconds = 5.0;
  [document.project addAsset: asset];
  return asset;
}

static VEClip *Clip(VEMediaAsset *asset)
{
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = 3.0;
  return clip;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [VETimelinePasteboard setPasteboardName:
    [NSString stringWithFormat: @"VideoEditTest%d", getpid()]];
  [NSApplication sharedApplication];

  VideoDocument *from = NewDocument();
  VEMediaAsset *film = AddAsset(from, @"film.mp4", VEMediaTypeVideo);
  VEMediaAsset *song = AddAsset(from, @"song.wav", VEMediaTypeAudio);
  VEMediaAsset *shared = AddAsset(from, @"shared.mp4", VEMediaTypeVideo);
  AddAsset(from, @"unused.mp4", VEMediaTypeVideo);
  [from.project.timeline appendClipsToMain: @[ Clip(film), Clip(shared) ]];
  [[[[VEAddClipsCommand alloc] initWithTimeline: from.project.timeline
      clips: @[ Clip(song) ] onTrack: VETrackKindMusic atTime: 0.0]
     autorelease] execute];

  VideoDocument *to = NewDocument();
  VETimeline *timeline = to.project.timeline;
  VEMediaAsset *known = AddAsset(to, @"shared.mp4", VEMediaTypeVideo);

  [from.timelineController timelineViewDidRequestSelectAll: nil];
  [from.timelineController timelineViewDidRequestCopySelected: nil];
  [to.timelineController timelineViewDidRequestPaste: nil];

  PASS([timeline.mainTrack.clips count] == 2
       && [[timeline trackForKind: VETrackKindMusic].clips count] == 1,
       "films go on the storyline and the song on the music track "
       "(%lu, %lu)", (unsigned long)[timeline.mainTrack.clips count],
       (unsigned long)[[timeline trackForKind: VETrackKindMusic].clips count]);
  BOOL allKnown = YES;
  for (VEClip *clip in timeline.allClips)
    allKnown = allKnown && [to.project assetWithID: clip.assetID] != nil;
  PASS(allKnown, "every pasted clip has its media in the project");
  PASS([to.project.assets count] == 3, "media that is not used does not come "
       "along (%lu)", (unsigned long)[to.project.assets count]);
  PASS([[timeline.mainTrack.clips lastObject].assetID
          isEqual: known.uniqueID],
       "media that is here already is used");
  PASS([to.project assetWithID: film.uniqueID] != film,
       "the projects do not share the media itself");

  [to.commandStack undo];
  PASS([timeline.allClips count] == 0 && [to.project.assets count] == 1
       && ![to.commandStack canUndo], "one undo takes all of it back");
  [to.commandStack redo];
  PASS([timeline.allClips count] == 3 && [to.project.assets count] == 3,
       "and redo brings it again");

  [to.timelineController timelineViewDidRequestPaste: nil];
  PASS([timeline.allClips count] == 6 && [to.project.assets count] == 3,
       "pasting again adds clips, no media");

  [VETimelinePasteboard copyClips: @[ Clip(film) ]];
  [to.commandStack undo];
  [to.commandStack undo];
  [to.timelineController timelineViewDidRequestPaste: nil];
  PASS([timeline.allClips count] == 0,
       "a clip whose media nobody knows is not pasted");

  [from close];
  [to close];
  [from release];
  [to release];
  [[NSFileManager defaultManager] removeItemAtPath: Temporary() error: NULL];
  [arp release];
  return 0;
}
