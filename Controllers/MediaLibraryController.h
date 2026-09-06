/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VideoDocument;
@class VEMediaBrowserView;
@class VEImportQueue;

@interface MediaLibraryController : NSObject
{
  VideoDocument *_document;
  VEMediaBrowserView *_browserView;
  VEImportQueue *_importQueue;
}

@property (nonatomic, assign) VideoDocument *document;

- (void)setBrowserView:(VEMediaBrowserView *)view;
- (VEMediaBrowserView *)browserView;
- (void)importFiles:(NSArray<NSURL *> *)urls;
- (void)removeSelectedAssets;
- (void)renameSelectedAsset:(NSString *)newName;

@end
