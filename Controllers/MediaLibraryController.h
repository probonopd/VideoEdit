/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VideoDocument;
@class VEMediaBrowserView;
@class VEImportQueue;
@class VEMediaAsset;

@interface MediaLibraryController : NSObject
{
  VideoDocument *_document;
  VEMediaBrowserView *_browserView;
  VEImportQueue *_importQueue;
  /* What the browser shows, to notice when an edit changed the library. */
  NSArray *_shownNames;
  NSArray *_shownIDs;
  NSArray *_shownPlaces;
}

@property (nonatomic, assign) VideoDocument *document;

- (void)setBrowserView:(VEMediaBrowserView *)view;
- (VEMediaBrowserView *)browserView;
/* Takes everything in, folders as well as files. What is in the library
 * already is chosen there instead of being added a second time. */
- (void)importFiles:(NSArray<NSURL *> *)urls;
/* For files that go straight into the film: hands over what the library has
 * of them already and what was read from the others, in the order of the
 * files. The new ones are not in the library yet, so that they get there in
 * the same step as into the film. */
- (void)importFiles:(NSArray<NSURL *> *)urls
          thenPlace:(void (^)(NSArray<VEMediaAsset *> *assets))place;
/* Asks before a folder with many files is imported; it may not be the one
 * the user meant. */
- (BOOL)confirmImportOfCount:(NSUInteger)count from:(NSString *)folder;
/* The library entry of a file, nil when it has none. */
- (VEMediaAsset *)assetForFile:(NSString *)path;
/* A voice-over that was just recorded: into the library and onto a sound
 * track at this time, as one step. */
- (void)importVoiceOver:(NSURL *)url atTime:(double)time
          enhancesVoice:(BOOL)enhances;
- (void)importData:(NSData *)data withExtension:(NSString *)extension;
/* Fills in the thumbnails and waveforms a project opened from disk does
 * not carry, in the background, and shows them as they arrive. */
- (void)prepareMissingAssetPreviews;
- (void)refreshBrowserAssets;
- (void)stopImporting:(id)sender;
/* The Stop button beside the work the library shows: the import, or the
 * proxies when nothing is imported. */
- (void)stopActivity:(id)sender;
/* Shows what the proxies are doing, unless files are being imported. */
- (void)proxyActivityDidChange;
- (void)addImportedAssets:(NSArray<VEMediaAsset *> *)assets;
/* Says which files could not be read, and why. */
- (void)tellAboutFailures:(NSDictionary<NSURL *, NSError *> *)errors
                 imported:(NSUInteger)imported;
- (void)removeSelectedAssets;
- (void)removeAssets:(NSArray<VEMediaAsset *> *)assets;
- (NSArray *)clipsUsingAssets:(NSArray<VEMediaAsset *> *)assets;
- (void)addAssetsToTimeline:(NSArray<VEMediaAsset *> *)assets;
- (void)renameAsset:(VEMediaAsset *)asset to:(NSString *)newName;
- (void)promptToRenameAsset:(VEMediaAsset *)asset;

@end
