/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MediaLibraryController.h"

#import "VideoDocument.h"
#import "VEMediaBrowserView.h"
#import "VEImportQueue.h"
#import "TimelineController.h"
#import "VEProject.h"
#import "VEMediaAsset.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"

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

  for (NSURL *url in errors)
    {
      NSLog(@"MediaLibraryController: import failed for %@: %@",
            url.path, errors[url].localizedDescription);
    }
}

- (void)addImportedAssets:(NSArray<VEMediaAsset *> *)assets
{
  for (VEMediaAsset *asset in assets)
    [_document.project addAsset: asset];

  [self refreshBrowserAssets];
}

#pragma mark - Removal

- (void)removeSelectedAssets
{
  NSArray<VEMediaAsset *> *selected = [_browserView selectedAssets];
  if ([selected count] == 0)
    return;

  for (VEMediaAsset *asset in selected)
    {
      NSError *error = nil;
      if ([_document.project removeAsset: asset.uniqueID error: &error] == NO)
        {
          if (error != nil)
            {
              NSAlert *alert = [[NSAlert alloc] init];
              [alert setMessageText: @"Cannot Remove Media"];
              [alert setInformativeText: error.localizedDescription];
              [alert runModal];
              [alert release];
            }
        }
    }

  [self refreshBrowserAssets];
}

#pragma mark - Rename

- (void)renameSelectedAsset:(NSString *)newName
{
  NSArray<VEMediaAsset *> *selected = [_browserView selectedAssets];
  if ([selected count] != 1)
    return;
  VEMediaAsset *asset = selected.firstObject;
  asset.name = newName;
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
  NSArray<VEMediaAsset *> *selected = [_browserView selectedAssets];
  if ([selected count] == 0)
    return;

  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (VEMediaAsset *asset in selected)
    {
      VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
      clip.sourceIn = 0.0;
      clip.sourceOut = asset.durationSeconds > 0.0 ? asset.durationSeconds : _document.project.settings.defaultImageDuration;
      [clips addObject: clip];
    }

  if ([clips count] > 0)
    {
      VECommandStack *stack = _document.commandStack;
      VEAddClipsCommand *cmd =
        [[VEAddClipsCommand alloc] initWithTimeline: _document.project.timeline
                                             clips: clips];
      [stack executeCommand: cmd];
      [cmd release];
    }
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
