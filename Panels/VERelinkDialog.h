/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEMediaAsset;
@class VERelinkDialog;

@protocol VERelinkDialogDelegate <NSObject>
/* The files that were found together, keyed by the ID of their asset. */
- (void)relinkDialog:(VERelinkDialog *)dialog
         didFindFiles:(NSDictionary<NSString *, NSURL *> *)places;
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

/* Whether a file is a LUT; anything else is media. LUTs are no assets of
 * the project, but the dialog is given one for each that is missing. */
+ (BOOL)isLookupTable:(NSURL *)url;

+ (void)presentWithAssets:(NSArray<VEMediaAsset *> *)missingAssets
                delegate:(id<VERelinkDialogDelegate>)delegate;

/* Files anywhere below a folder that are the ones the assets lost, keyed by
 * asset ID (SPEC 31). The name has to be the same, and so has the size of
 * the file or else what kind of media it is and how long. Of several the
 * one nearest to the folder is taken. */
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
