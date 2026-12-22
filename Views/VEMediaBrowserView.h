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
/* Files dropped onto the browser from outside (SPEC 7 drag-and-drop import). */
- (void)mediaBrowser:(id)browser didDropFiles:(NSArray<NSURL *> *)fileURLs;
/* Raw image/video data dropped - import queue saves to temp and processes. */
- (void)mediaBrowser:(id)browser didDropData:(NSData *)data withExtension:(NSString *)extension;
/* Drag reorder: asset moved from one index to another within the library. */
- (void)mediaBrowser:(id)browser requestReorderOfAsset:(VEMediaAsset *)asset fromIndex:(NSInteger)fromIndex toIndex:(NSInteger)toIndex;
@end

/* Media library pane (SPEC 6): searchable, sortable icon grid drawn by a
 * single custom view - no per-cell GUI objects - with multi-select,
 * rename/remove context menu and drag source support. */
@interface VEMediaBrowserView : NSView

@property (nonatomic, assign) IBOutlet id <VEMediaBrowserViewDelegate> delegate;

/* Replaces the whole library contents shown by the browser. */
- (void)setAssets:(NSArray<VEMediaAsset *> *)assets;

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
