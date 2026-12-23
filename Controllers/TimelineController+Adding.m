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

/* A clip is not cut nearer to one of its ends than this. */
static const double kSmallestPiece = 0.11;

@implementation TimelineController (Adding)

- (VEClip *)clipForAsset:(VEMediaAsset *)asset
{
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  VETimeRange *marked = [self.document.viewerController
                          markedRangeForAsset: asset];
  clip.sourceIn = marked != nil ? marked.startTime : 0.0;
  if (marked != nil)
    clip.sourceOut = marked.endTime;
  else if (asset.durationSeconds > 0.0)
    clip.sourceOut = asset.durationSeconds;
  else
    clip.sourceOut = self.document.project.settings.defaultImageDuration;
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

/* The storyline clip a new one would have to go into the middle of. In a
 * transition there are two, and the cut between them serves. */
- (VEClip *)storylineClipToOpenAtTime:(double)time
{
  VEClip *found = nil;
  for (VEClip *clip in self.document.project.timeline.mainTrack.clips)
    if (time > clip.timelineStart && time < clip.timelineEnd)
      {
        if (found != nil)
          return nil;
        found = clip;
      }
  return found;
}

/* The commands that put the clips into the storyline. */
- (NSArray<VECommand *> *)commandsForPictures:(NSArray<VEClip *> *)clips
                                    placement:(VEAddPlacement)placement
{
  VETimeline *timeline = self.document.project.timeline;
  double playhead = [self playheadTime];
  double end = [[[timeline mainTrack].clips valueForKeyPath:
                  @"@max.timelineEnd"] doubleValue];
  NSMutableArray<VECommand *> *commands = [NSMutableArray array];
  double time = end;
  if (((placement == VEAddAtNearestCut && playhead > 0.0)
       || placement == VEAddWhereDropped) && playhead < end)
    time = [timeline timeOfStorylineIndex:
             [timeline storylineIndexNearestTime: playhead withoutClips: nil]
                              withoutClips: nil];
  if (placement == VEAddAtPlayhead && playhead < end)
    {
      time = playhead;
      VEClip *open = [self storylineClipToOpenAtTime: playhead];
      double before = playhead - open.timelineStart;
      double behind = open.timelineEnd - playhead;
      if (open != nil && MIN(before, behind) > kSmallestPiece)
        {
          VESplitClipCommand *split =
            [[VESplitClipCommand alloc] initWithTimeline: timeline
                                                  clipID: open.uniqueID
                                                  atTime: playhead];
          [commands addObject: split];
          [split release];
        }
      else if (open != nil)
        time = before < behind ? open.timelineStart : open.timelineEnd;
    }
  VEAddClipsCommand *add = time < end
    ? [[VEAddClipsCommand alloc] initWithTimeline: timeline
                                            clips: clips
                                     insertAtTime: time]
    : [[VEAddClipsCommand alloc] initWithTimeline: timeline clips: clips];
  [commands addObject: add];
  [add release];
  return commands;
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
    [parts addObjectsFromArray: [self commandsForPictures: pictures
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
