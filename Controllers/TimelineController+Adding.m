/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController+Adding.h"

#import "VideoDocument.h"
#import "MediaLibraryController.h"
#import "VEMediaBrowserView.h"
#import "VEMediaDrop.h"
#import "ViewerController.h"
#import "VEProject.h"
#import "VEProject+Clips.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETimeRange.h"
#import "VEMediaAsset.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEAssetCommands.h"
#import "VEAddSoundCommand.h"
#import "VEClipStateCommand.h"
#import "VEFilmEdits.h"

@implementation TimelineController (Adding)

- (VEClip *)clipForAsset:(VEMediaAsset *)asset
{
  VEClip *clip = [self.document.project clipOfAsset: asset];
  VETimeRange *marked = [self.document.viewerController
                          markedRangeForAsset: asset];
  if (marked != nil)
    {
      clip.sourceIn = marked.startTime;
      clip.sourceOut = marked.endTime;
    }
  return clip;
}

- (NSArray<VEMediaAsset *> *)assetsNewToLibrary:(NSArray<VEMediaAsset *> *)assets
{
  NSMutableArray<VEMediaAsset *> *added = [NSMutableArray array];
  for (VEMediaAsset *asset in assets)
    if ([self.document.project assetWithID: asset.uniqueID] == nil)
      [added addObject: asset];
  return added;
}

- (NSArray<VECommand *> *)commandsToImport:(NSArray<VEMediaAsset *> *)assets
{
  NSArray<VEMediaAsset *> *added = [self assetsNewToLibrary: assets];
  if ([added count] == 0)
    return @[];
  return @[ [[[VEAddAssetsCommand alloc]
    initWithProject: self.document.project assets: added] autorelease] ];
}

/* Puts the clips into the storyline. A clip that is opened for them is not
 * cut close to one of its ends; they go to that end. */
- (VECommand *)commandForPictures:(NSArray<VEClip *> *)clips
                        placement:(VEAddPlacement)placement
{
  VEProject *project = self.document.project;
  VETimeline *timeline = project.timeline;
  double playhead = [self playheadTime];
  double end = [[[timeline mainTrack].clips valueForKeyPath:
                  @"@max.timelineEnd"] doubleValue];
  double time = end;
  if (((placement == VEAddAtNearestCut && playhead > 0.0)
       || placement == VEAddWhereDropped) && playhead < end)
    time = [timeline timeOfStorylineIndex:
             [timeline storylineIndexNearestTime: playhead withoutClips: nil]
                              withoutClips: nil];
  if (placement == VEAddAtPlayhead && playhead < end)
    time = [VEFilmEdits placeForClipsNearTime: playhead inProject: project];
  if (time >= end)
    return [[[VEAddClipsCommand alloc] initWithTimeline: timeline
                                                  clips: clips] autorelease];
  return [VEFilmEdits commandToInsertClips: clips atTime: time
                                 inProject: project name: _(@"Add to Film")
                                     error: NULL];
}

- (void)addAssets:(NSArray<VEMediaAsset *> *)assets
        placement:(VEAddPlacement)placement
{
  VideoDocument *document = self.document;
  if ([assets count] == 0 || document == nil)
    return;

  VETimeline *timeline = document.project.timeline;
  NSMutableArray<VEClip *> *pictures = [NSMutableArray array];
  NSMutableArray<VEClip *> *sounds = [NSMutableArray array];
  for (VEMediaAsset *asset in assets)
    [(asset.mediaType == VEMediaTypeAudio ? sounds : pictures)
      addObject: [self clipForAsset: asset]];

  double playhead = [self playheadTime];
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  [parts addObjectsFromArray: [self commandsToImport: assets]];
  /* Before the sound: opening the storyline would push that away from the
   * pictures it came with. */
  if ([pictures count] > 0)
    [parts addObject: [self commandForPictures: pictures
                                     placement: placement]];
  if ([sounds count] > 0)
    {
      double time = playhead;
      if (placement == VEAddAtEnd)
        time = [[[timeline trackForKind: VETrackKindMusic].clips
                  valueForKeyPath: @"@max.timelineEnd"] doubleValue];
      VEAddSoundCommand *part =
        [[VEAddSoundCommand alloc] initWithTimeline: timeline
                                              clips: sounds
                                   preferredTrackID: nil
                                             atTime: time
                                               name: _(@"Add to Film")];
      [parts addObject: part];
      [part release];
    }

  VEGroupCommand *cmd = [[VEGroupCommand alloc] initWithName: _(@"Add to Film")
                                                    commands: parts];
  [document.commandStack executeCommand: cmd];
  [cmd release];

  /* The commands add copies, which keep the IDs. */
  if ([pictures count] > 0)
    playhead = [[timeline clipWithID: [[pictures lastObject] uniqueID]]
                 timelineEnd];
  [self refreshAfterModelChange: self];
  if ([sounds count] > 0)
    [[self timelineView] revealTrackOfClipWithID:
      [[sounds firstObject] uniqueID]];
  [self setPlayheadTime: playhead];
  [document.viewerController showTimelineAtTime: playhead];
}

- (void)replaceMediaOfClipWithID:(NSString *)clipID
                       withAsset:(VEMediaAsset *)asset
{
  VEProject *project = self.document.project;
  if ([project.timeline clipWithID: clipID] == nil)
    return;
  NSString *assetID = asset.uniqueID;
  double media = asset.durationSeconds;
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  if ([project assetWithID: assetID] == nil)
    [parts addObject: [[[VEAddAssetsCommand alloc]
      initWithProject: project assets: @[ asset ]] autorelease]];
  VEClipStateCommand *swap =
    [[VEClipStateCommand alloc]
        initWithTimeline: project.timeline
                  clipID: clipID
                    name: _(@"Replace Media")
                mutation: ^(VEClip *clip) {
                  [clip replaceSourceWithAssetID: assetID];
                  /* A photo has no end. */
                  if (media <= 0.0)
                    return;
                  if (clip.isFrozen)
                    {
                      double held = [clip sourceDuration];
                      clip.sourceIn = MIN(clip.sourceIn, media);
                      clip.sourceOut = clip.sourceIn + held;
                      return;
                    }
                  /* An earlier part before a shorter one. */
                  double surplus = MAX(0.0, clip.sourceOut - media);
                  clip.sourceIn = MAX(0.0, clip.sourceIn - surplus);
                  clip.sourceOut = MIN(clip.sourceOut, media);
                }];
  [parts addObject: swap];
  [swap release];
  VEGroupCommand *cmd =
    [[VEGroupCommand alloc] initWithName: _(@"Replace Media")
                                commands: parts];
  [self.document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshAfterModelChange: self];
}

/* The button belongs to what the viewer shows; when that is one of several
 * chosen in the library, all of them are meant. */
- (void)viewerDidRequestAddToTimeline:(id)viewer
{
  (void)viewer;
  VEMediaAsset *shown = [self.document.viewerController currentAsset];
  if (shown == nil)
    return;
  NSArray<VEMediaAsset *> *chosen =
    [[self.document.mediaLibraryController browserView] selectedAssets];
  [self addAssets: [chosen containsObject: shown] ? chosen : @[ shown ]
        placement: VEAddAtNearestCut];
}

/* Dropped on the picture: the same as the Add button. */
- (void)viewer:(id)viewer didAcceptDrop:(VEMediaDrop *)drop
{
  (void)viewer;
  NSArray<VEMediaAsset *> *assets =
    [drop assetsInProject: self.document.project];
  if ([assets count] > 0)
    [self addAssets: assets placement: VEAddAtNearestCut];
  else
    [self.document.mediaLibraryController importFiles: drop.files
      thenPlace: ^(NSArray<VEMediaAsset *> *imported)
      {
        [self addAssets: imported placement: VEAddAtNearestCut];
      }];
}

@end
