/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Taking media out of a project takes every clip that used it with it, so
 * undo has to bring both back, on the tracks and at the times they were
 * on; anything else loses the cut. Renaming media is undoable too. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEProject.h"
#import "VEMediaAsset.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEAssetCommands.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VEProject *project = [VEProject new];
  VEMediaAsset *asset = [VEMediaAsset new];
  asset.name = @"music.wav";
  asset.durationSeconds = 6.0;
  [project addAsset: asset];

  VEClip *onStoryline = [VEClip clipWithAssetID: asset.uniqueID];
  onStoryline.sourceOut = 3.0;
  [project.timeline appendClipsToMain: @[ onStoryline ]];
  [onStoryline release];

  VEClip *underneath = [VEClip clipWithAssetID: asset.uniqueID];
  underneath.sourceOut = 2.0;
  underneath.timelineStart = 5.0;
  [[project.timeline trackForKind: VETrackKindMusic] addClip: underneath];
  [underneath release];

  VERemoveAssetsCommand *cmd =
    [[VERemoveAssetsCommand alloc] initWithProject: project
                                          assetIDs: @[ asset.uniqueID ]];
  PASS([cmd execute], "the media is taken out of the project");
  PASS([project.assets count] == 0, "the library is empty");
  PASS([[project.timeline allClips] count] == 0,
       "and no clip is left pointing at media that is gone");

  [cmd undo];
  PASS([project.assets count] == 1, "undo brings the media back");
  PASS([project.timeline.mainTrack.clips count] == 1,
       "with the clip on the storyline");
  VETrack *music = [project.timeline trackForKind: VETrackKindMusic];
  PASS([music.clips count] == 1, "and the one under it");
  PASS(fabs([[music.clips firstObject] timelineStart] - 5.0) < 1e-9,
       "where it was (%g)", [[music.clips firstObject] timelineStart]);

  [cmd redo];
  PASS([project.assets count] == 0 && [[project.timeline allClips] count] == 0,
       "and it can be taken out again");
  [cmd undo];
  PASS([[project.timeline allClips] count] == 2,
       "and brought back again");
  [cmd release];

  /* Renaming. */
  VERenameAssetCommand *rename =
    [[VERenameAssetCommand alloc]
        initWithProject: project
                assetID: [[project.assets firstObject] uniqueID]
                newName: @"soundtrack.wav"];
  PASS([rename execute], "media can be renamed");
  PASS_EQUAL([[project.assets firstObject] name], @"soundtrack.wav",
             "the new name is there");
  [rename undo];
  PASS_EQUAL([[project.assets firstObject] name], @"music.wav",
             "and the old one comes back");
  [rename release];

  [project release];
  [asset release];
  [arp release];
  return 0;
}
