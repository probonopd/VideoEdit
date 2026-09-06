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

- (instancetype)initWithAssets:(NSArray<VEMediaAsset *> *)missingAssets;
- (void)runModal;

@end
