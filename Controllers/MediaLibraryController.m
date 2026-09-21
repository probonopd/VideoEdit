/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MediaLibraryController.h"

#import "VideoDocument.h"
#import "VEMediaBrowserView.h"
#import "VEImportQueue.h"
#import "VEErrorPanel.h"
#import "VETextPrompt.h"
#import "TimelineController.h"
#import "VEProject.h"
#import "VEMediaAsset.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEAssetCommands.h"

@interface MediaLibraryController () <VEMediaBrowserViewDelegate>
@end

@implementation MediaLibraryController

@synthesize document = _document;

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _importQueue = [[VEImportQueue alloc] init];
    }
  return self;
}

- (void)dealloc
{
  [_importQueue release];
  [_browserView release];
  [super dealloc];
}

- (void)setBrowserView:(VEMediaBrowserView *)view
{
  if (_browserView == view)
    return;
  [_browserView release];
  _browserView = [view retain];
  [_browserView setAssets: _document.project.assets];
}

- (VEMediaBrowserView *)browserView
{
  return _browserView;
}

- (void)refreshBrowserAssets
{
  [_browserView setAssets: _document.project.assets];
  [_browserView reloadData];
}

- (void)prepareMissingAssetPreviews
{
  if (_document.project == nil)
    return;
  MediaLibraryController *controller = self;
  [_importQueue prepareAssets: _document.project.assets
                   completion: ^(NSArray<VEMediaAsset *> *prepared) {
                     (void)prepared;
                     [controller refreshBrowserAssets];
                     [controller->_document.timelineController
                       refreshAfterModelChange: controller];
                   }];
}

#pragma mark - Import

- (void)importFiles:(NSArray<NSURL *> *)urls
{
  /* A folder stands for the media inside it (SPEC 7). */
  urls = [VEImportQueue mediaFilesInURLs: urls];
  if ([urls count] == 0)
    return;

  _importQueue.progressHandler = ^(NSInteger completed, NSInteger total)
    {
      (void)completed;
      (void)total;
    };

  __block MediaLibraryController *blockSelf = self;
  [_importQueue importFiles: urls
      completionHandler: ^(NSArray<VEMediaAsset *> *assets,
                          NSDictionary<NSURL *, NSError *> *errors)
    {
      [blockSelf handleImportCompletion: assets errors: errors];
    }];
}

- (void)importData:(NSData *)data withExtension:(NSString *)extension
{
  __block MediaLibraryController *blockSelf = self;
  [_importQueue importData: data withExtension: extension
      completionHandler: ^(NSArray<VEMediaAsset *> *assets,
                          NSDictionary<NSURL *, NSError *> *errors)
    {
      [blockSelf handleImportCompletion: assets errors: errors];
    }];
}

- (void)handleImportCompletion:(NSArray<VEMediaAsset *> *)assets
                        errors:(NSDictionary<NSURL *, NSError *> *)errors
{
  /* VEImportQueue already delivers on the main thread via performSelectorOnMainThread. */
  if ([assets count] == 0 && [errors count] == 0)
    return;

  [self addImportedAssets: assets];

  if ([errors count] == 0)
    return;

  /* Files that could not be read are said out loud, not only logged. */
  NSMutableArray<NSString *> *names = [NSMutableArray array];
  NSMutableArray<NSString *> *details = [NSMutableArray array];
  for (NSURL *url in errors)
    {
      [names addObject: [[url path] lastPathComponent]];
      [details addObject: [NSString stringWithFormat: @"%@: %@",
                           [url path],
                           [errors[url] localizedDescription]]];
    }

  NSString *message = [names count] == 1
    ? [NSString stringWithFormat: _(@"%@ could not be imported."),
                [names firstObject]]
    : [NSString stringWithFormat: _(@"%lu files could not be imported."),
                (unsigned long)[names count]];
  [VEErrorPanel presentMessage: message
                   explanation: _(@"They may be damaged or in a format "
                                  "VideoEdit cannot read.")
                        detail: [details componentsJoinedByString: @"\n"]];
}

/* Through the command stack like every other change to the project, so
 * an import can be taken back and the project knows it has something to
 * save. */
- (void)addImportedAssets:(NSArray<VEMediaAsset *> *)assets
{
  if ([assets count] == 0 || _document == nil)
    return;
  VEAddAssetsCommand *cmd =
    [[VEAddAssetsCommand alloc] initWithProject: _document.project
                                         assets: assets];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshBrowserAssets];
}

#pragma mark - Removal

- (void)removeSelectedAssets
{
  [self removeAssets: [_browserView selectedAssets]];
}

/* The clips that would go with this media, so the user can be asked
 * before it is taken out from under them (SPEC 6). */
- (NSArray<VEClip *> *)clipsUsingAssets:(NSArray<VEMediaAsset *> *)assets
{
  NSMutableArray<NSString *> *assetIDs = [NSMutableArray array];
  for (VEMediaAsset *asset in assets)
    if (asset.uniqueID != nil)
      [assetIDs addObject: asset.uniqueID];

  NSMutableArray<VEClip *> *used = [NSMutableArray array];
  for (VEClip *clip in [_document.project.timeline allClips])
    if (clip.assetID != nil && [assetIDs containsObject: clip.assetID])
      [used addObject: clip];
  return used;
}

/* Through the command stack: taking media out of a project takes the
 * clips that used it with it, which must be undoable. */
- (void)removeAssets:(NSArray<VEMediaAsset *> *)assets
{
  if ([assets count] == 0 || _document == nil)
    return;

  /* Media that is on the timeline is never taken away silently. */
  NSUInteger inUse = [[self clipsUsingAssets: assets] count];
  if (inUse > 0)
    {
      NSAlert *alert = [[NSAlert alloc] init];
      alert.messageText = _(@"Remove media that is in use?");
      alert.informativeText = inUse == 1
        ? _(@"A clip in this project uses this media and will be removed "
            @"with it. This can be undone.")
        : [NSString stringWithFormat:
            _(@"%lu clips in this project use this media and will be "
              @"removed with it. This can be undone."),
            (unsigned long)inUse];
      [alert addButtonWithTitle: _(@"Remove")];
      [alert addButtonWithTitle: _(@"Cancel")];
      NSInteger answer = [alert runModal];
      [alert release];
      if (answer != NSAlertFirstButtonReturn)
        return;
    }

  NSMutableArray<NSString *> *assetIDs =
    [NSMutableArray arrayWithCapacity: [assets count]];
  for (VEMediaAsset *asset in assets)
    [assetIDs addObject: asset.uniqueID];

  VERemoveAssetsCommand *cmd =
    [[VERemoveAssetsCommand alloc] initWithProject: _document.project
                                          assetIDs: assetIDs];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [_document.timelineController refreshAfterModelChange: self];

  [self refreshBrowserAssets];
}

#pragma mark - Rename

/* Asks for the new name; there is no place in the browser to type it. */
- (void)promptToRenameAsset:(VEMediaAsset *)asset
{
  NSString *name = [VETextPrompt runWithTitle: _(@"Rename Media")
                                        label: _(@"Name:")
                                         text: asset.name];
  if (name != nil)
    [self renameAsset: asset to: name];
}

- (void)renameAsset:(VEMediaAsset *)asset to:(NSString *)newName
{
  if (asset == nil || [newName length] == 0 || _document == nil)
    return;
  VERenameAssetCommand *cmd =
    [[VERenameAssetCommand alloc] initWithProject: _document.project
                                          assetID: asset.uniqueID
                                          newName: newName];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshBrowserAssets];
}

#pragma mark - VEMediaBrowserViewDelegate

- (void)mediaBrowserDidChangeSelection:(id)browser
{
  (void)browser;
}

- (void)mediaBrowserDidRequestAddToTimeline:(id)browser
{
  (void)browser;
  [self addAssetsToTimeline: [_browserView selectedAssets]];
}

/* Sound plays under the film on the music track at the playhead, every
 * other kind of media follows on the storyline. */
- (void)addAssetsToTimeline:(NSArray<VEMediaAsset *> *)assets
{
  if ([assets count] == 0 || _document == nil)
    return;

  NSMutableArray<VEClip *> *storyline = [NSMutableArray array];
  NSMutableArray<VEClip *> *sound = [NSMutableArray array];
  for (VEMediaAsset *asset in assets)
    {
      VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
      clip.sourceIn = 0.0;
      clip.sourceOut = asset.durationSeconds > 0.0
        ? asset.durationSeconds
        : _document.project.settings.defaultImageDuration;
      [(asset.mediaType == VEMediaTypeAudio ? sound : storyline)
        addObject: clip];
      [clip release];
    }

  if ([storyline count] > 0)
    {
      VEAddClipsCommand *cmd =
        [[VEAddClipsCommand alloc]
            initWithTimeline: _document.project.timeline
                       clips: storyline];
      [_document.commandStack executeCommand: cmd];
      [cmd release];
    }
  if ([sound count] > 0)
    {
      VEAddClipsCommand *cmd =
        [[VEAddClipsCommand alloc]
            initWithTimeline: _document.project.timeline
                       clips: sound
                     onTrack: VETrackKindMusic
                      atTime: [_document.timelineController playheadTime]];
      [_document.commandStack executeCommand: cmd];
      [cmd release];
    }
  [_document.timelineController refreshAfterModelChange: self];
}

- (void)mediaBrowser:(id)browser didDropFiles:(NSArray<NSURL *> *)fileURLs
{
  (void)browser;
  [self importFiles: fileURLs];
}

- (void)mediaBrowser:(id)browser requestRenameOfAsset:(VEMediaAsset *)asset
{
  (void)browser;
  (void)asset;
}

- (void)mediaBrowser:(id)browser requestRemovalOfAssets:(NSArray<VEMediaAsset *> *)assets
{
  (void)browser;
  (void)assets;
  [self removeSelectedAssets];
}

- (void)mediaBrowser:(id)browser requestReorderOfAsset:(VEMediaAsset *)asset fromIndex:(NSInteger)fromIndex toIndex:(NSInteger)toIndex
{
  (void)browser;
  if (asset == nil)
    return;

  if (toIndex > fromIndex)
    toIndex -= 1;

  if (toIndex < 0)
    toIndex = 0;

  [_document.project reorderAsset: asset toIndex: toIndex];
  [self refreshBrowserAssets];
}

@end
