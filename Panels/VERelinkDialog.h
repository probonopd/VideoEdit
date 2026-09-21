/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEMediaAsset;
@class VERelinkDialog;

@protocol VERelinkDialogDelegate <NSObject>
- (void)relinkDialog:(VERelinkDialog *)dialog
          didRelinkAsset:(VEMediaAsset *)asset
                   toURL:(NSURL *)url;
- (void)relinkDialogDidIgnoreAsset:(VERelinkDialog *)dialog
                             asset:(VEMediaAsset *)asset;
- (void)relinkDialogDidFinish:(VERelinkDialog *)dialog;
@end

typedef NS_ENUM(NSInteger, VERelinkResult)
{
  VERelinkResultLocateFile = 0,
  VERelinkResultLocateFolder = 1,
  VERelinkResultRelinkMatching = 2,
  VERelinkResultIgnore = 3
};

@interface VERelinkDialog : NSWindow
{
  NSArray<VEMediaAsset *> *_missingAssets;
  NSMutableDictionary<NSString *, NSNumber *> *_results;
  id<VERelinkDialogDelegate> _relinkDelegate;
}

@property (nonatomic, readonly) NSArray<VEMediaAsset *> *missingAssets;
@property (nonatomic, readonly) NSDictionary<NSString *, NSNumber *> *results;
@property (nonatomic, assign) id<VERelinkDialogDelegate> relinkDelegate;

+ (void)presentWithAssets:(NSArray<VEMediaAsset *> *)missingAssets
                delegate:(id<VERelinkDialogDelegate>)delegate;

/* Files anywhere below a folder whose name is the one an asset lost,
 * keyed by asset ID. Only names decide, so nothing unrelated is ever put
 * in a project's place (SPEC 31). */
+ (NSDictionary<NSString *, NSURL *> *)
    matchesForAssets:(NSArray<VEMediaAsset *> *)assets
            inFolder:(NSURL *)folder;

- (instancetype)initWithAssets:(NSArray<VEMediaAsset *> *)missingAssets;
- (void)runModal;

/* The list of missing files, one line per asset. */
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView;
- (id)tableView:(NSTableView *)tableView
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row;
- (void)locateFile:(id)sender;

@end
