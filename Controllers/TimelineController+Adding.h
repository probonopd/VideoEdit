/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController.h"

@class VEMediaAsset;
@class VECommand;

typedef NS_ENUM(NSInteger, VEAddPlacement) {
  /* At the cut nearest to the playhead while that is inside the film,
   * after the last clip otherwise. */
  VEAddAtNearestCut,
  /* The same at the beginning of the film too, for what is dropped there. */
  VEAddWhereDropped,
  /* Exactly at the playhead; a clip under it is cut in two. */
  VEAddAtPlayhead,
  /* After the last clip. */
  VEAddAtEnd
};

/* How media from the library gets into the film. The Add button, a double
 * click, Return, the menus and a drop on the storyline all come here, so
 * that the same thing always happens. */
@interface TimelineController (Adding)

/* Media that the library does not have goes there too.
 * Pictures go into the storyline, one after the other, and the playhead
 * moves behind them, so that what is added next follows; sound goes onto
 * the music track. Media that was marked with Set In and Set Out comes
 * with that part of it only. One undo step; the viewer shows the film. */
- (void)addAssets:(NSArray<VEMediaAsset *> *)assets
        placement:(VEAddPlacement)placement;

/* What of this media the library does not have yet, and the commands that
 * put it there, which go into the same step as its clips. */
- (NSArray<VEMediaAsset *> *)assetsNewToLibrary:(NSArray<VEMediaAsset *> *)assets;
- (NSArray<VECommand *> *)commandsToImport:(NSArray<VEMediaAsset *> *)assets;

/* A clip of the media as it is added: the marked part or all of it, a
 * photo as long as the project says. */
- (VEClip *)clipForAsset:(VEMediaAsset *)asset;

/* Puts other media, new to the library, in the place of a clip's. The clip
 * keeps its place, its settings and its length, or gets shorter when the
 * new media does not last as long. One undo step. */
- (void)replaceMediaOfClipWithID:(NSString *)clipID
                       withAsset:(VEMediaAsset *)asset;

@end
