/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VETimelineCommand.h"

@class VEProject;
@class VEMediaAsset;
@class VETimeline;

/* Undoable media-library operations (SPEC 14 lists import as an undoable
 * editing operation). Asset commands snapshot serialized assets so undo
 * restores the exact metadata, thumbnails references included. */

/* Adds assets to the project's media library. Refused atomically when any
 * asset ID is already present. */
@interface VEAddAssetsCommand : VECommand

- (instancetype)initWithProject:(VEProject *)project
                         assets:(NSArray<VEMediaAsset *> *)assets;

@end

/* Removes assets and every timeline clip referencing them. Undo puts each
 * asset back at its place in the library, and the clips into the film. */
@interface VERemoveAssetsCommand : VETimelineCommand

- (instancetype)initWithProject:(VEProject *)project
                       assetIDs:(NSArray<NSString *> *)assetIDs;

@end

/* Renames the logical project name of an asset without touching its file. */
@interface VERenameAssetCommand : VECommand

- (instancetype)initWithProject:(VEProject *)project
                        assetID:(NSString *)assetID
                        newName:(NSString *)newName;

@end

/* Media that was found again: asset IDs and where their files are now.
 * Undo gives them the places back that they had, found or not. Refused when
 * one of the files is not there. */
@interface VERelinkAssetsCommand : VECommand

- (instancetype)initWithProject:(VEProject *)project
                         places:(NSDictionary<NSString *, NSURL *> *)places;

@end

/* The subtitles of the whole film, replaced in one step: taking a set in
 * or clearing them is one thing the user did. */
@interface VESetSubtitlesCommand : VECommand

- (instancetype)initWithProject:(VEProject *)project
                      subtitles:(NSArray *)subtitles
                           name:(NSString *)name;

@end

/* Automatic photo motion (SPEC 22): writes scale/position keyframes across
 * the clip's timeline duration. None clears the motion keyframes again. */
typedef NS_ENUM(NSInteger, VEMotionPreset)
{
  VEMotionPresetNone = 0,
  VEMotionPresetZoomIn = 1,
  VEMotionPresetZoomOut = 2,
  VEMotionPresetPanLeft = 3,
  VEMotionPresetPanRight = 4
};

@interface VEApplyMotionPresetCommand : VECommand

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                          preset:(VEMotionPreset)preset;

@end
