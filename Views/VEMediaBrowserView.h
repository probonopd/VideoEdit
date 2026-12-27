/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEMediaAsset;

/* Drag payload written when the user drags assets out of the browser
 * (towards the timeline agent, which registers this type later). */
extern NSString * const VEMediaBrowserAssetsPasteboardType;

@protocol VEMediaBrowserViewDelegate <NSObject>
@optional
- (void)mediaBrowserDidChangeSelection:(id)browser;
/* Double-click means "add selection to the timeline" (SPEC 6). */
- (void)mediaBrowserDidRequestAddToTimeline:(id)browser;
- (void)mediaBrowser:(id)browser requestRenameOfAsset:(VEMediaAsset *)asset;
- (void)mediaBrowser:(id)browser requestRemovalOfAssets:(NSArray<VEMediaAsset *> *)assets;
/* The user wants to show where files are that were not found (SPEC 31). */
- (void)mediaBrowserDidRequestMissingMedia:(id)browser;
/* Files dropped onto the browser from outside (SPEC 7 drag-and-drop import). */
- (void)mediaBrowser:(id)browser didDropFiles:(NSArray<NSURL *> *)fileURLs;
/* Raw image/video data dropped - import queue saves to temp and processes. */
- (void)mediaBrowser:(id)browser didDropData:(NSData *)data withExtension:(NSString *)extension;
@end

/* The bar became higher or lower. */
extern NSString * const VEMediaBrowserBarDidChangeNotification;

/* Media library pane (SPEC 6): searchable, sortable icon grid drawn by a
 * single custom view - no per-cell GUI objects - with multi-select,
 * rename/remove context menu and drag source support. */
@interface VEMediaBrowserView : NSView

/* Finds media by something else than its name as well. */
@property (nonatomic, copy) BOOL (^alsoFinds)(VEMediaAsset *asset,
                                              NSString *text);
- (NSSearchField *)searchField;

/* What stands above the media and does not scroll with them: search, sort
 * order and the work that is going on. VEMediaLibraryPane places it. */
- (NSView *)barView;
- (void)layoutBarForWidth:(CGFloat)width;
+ (NSColor *)groundColor;
/* As high as all media need, or as the scroll view around it: files can be
 * dropped anywhere in it. */
- (void)resizeToContent;

@property (nonatomic, assign) IBOutlet id <VEMediaBrowserViewDelegate> delegate;

/* Replaces the whole library contents shown by the browser. */
- (void)setAssets:(NSArray<VEMediaAsset *> *)assets;

/* The media that is on the timeline; it carries a sign, so that what was
 * not used yet can be told apart (SPEC 6). */
- (void)setUsedAssetIDs:(NSSet<NSString *> *)assetIDs;

/* Chooses these and scrolls to the first of them. */
- (void)selectAssets:(NSArray<VEMediaAsset *> *)assets;

/* A line above the media that says what is being imported, with a bar and
 * a Stop button that sends the action to the target. The fraction is
 * between 0 and 1; a nil text takes the line away. */
- (void)showActivity:(NSString *)text fraction:(double)fraction;
- (void)setActivityStopTarget:(id)target action:(SEL)action;
/* What the Stop button beside the work gives up. */
- (void)setActivityStopToolTip:(NSString *)toolTip;
@property (nonatomic, readonly) NSString *activityText;

/* What the pointer resting on a file tells about it. */
- (NSString *)toolTipForAsset:(VEMediaAsset *)asset;

/* Currently highlighted assets in display order. */
- (NSArray<VEMediaAsset *> *)selectedAssets;

/* Re-applies filter/sort and redraws; call after model-side renames so the
 * grid picks up new names without changing selection. */
- (void)reloadData;

/* Set sort mode programmatically. Tag maps to sort order:
 * 0=Name, 1=Kind, 2=Duration, 3=Date, 4=Size */
- (void)setSortByTag:(NSInteger)tag;
- (NSInteger)sortTag;

@end
