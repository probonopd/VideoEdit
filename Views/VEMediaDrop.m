/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMediaDrop.h"

#import "VEMediaAsset.h"
#import "VEMediaBrowserView.h"
#import "VEProject.h"

@implementation VEMediaDrop
{
  NSArray<NSString *> *_assetIDs;
  NSArray<NSURL *> *_files;
}

+ (NSArray<NSString *> *)pasteboardTypes
{
  return @[ VEMediaBrowserAssetsPasteboardType, NSFilenamesPboardType ];
}

+ (instancetype)dropFromPasteboard:(NSPasteboard *)board
{
  NSMutableArray *assetIDs = [NSMutableArray array];
  NSMutableArray *files = [NSMutableArray array];
  NSArray *types = [board types];
  /* What another application puts there may be anything. */
  if ([types containsObject: VEMediaBrowserAssetsPasteboardType])
    {
      id media = [board propertyListForType:
        VEMediaBrowserAssetsPasteboardType];
      if ([media isKindOfClass: [NSArray class]])
        for (id asset in media)
          if ([asset isKindOfClass: [NSDictionary class]]
              && asset[@"unique-id"] != nil)
            [assetIDs addObject: asset[@"unique-id"]];
    }
  if ([types containsObject: NSFilenamesPboardType])
    {
      id paths = [board propertyListForType: NSFilenamesPboardType];
      if ([paths isKindOfClass: [NSArray class]])
        for (id path in paths)
          if ([path isKindOfClass: [NSString class]])
            [files addObject: [NSURL fileURLWithPath: path]];
    }
  if ([assetIDs count] == 0 && [files count] == 0)
    return nil;
  VEMediaDrop *drop = [[[self alloc] init] autorelease];
  drop->_assetIDs = [assetIDs copy];
  drop->_files = [files copy];
  return drop;
}

- (void)dealloc
{
  [_assetIDs release];
  [_files release];
  [super dealloc];
}

- (NSArray<NSURL *> *)files
{
  return _files;
}

- (NSArray<VEMediaAsset *> *)assetsInProject:(VEProject *)project
{
  NSMutableArray *assets = [NSMutableArray array];
  for (NSString *assetID in _assetIDs)
    {
      VEMediaAsset *asset = [project assetWithID: assetID];
      if (asset != nil)
        [assets addObject: asset];
    }
  return assets;
}

@end
