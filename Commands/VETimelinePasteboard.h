/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEClip.h"

@class VEMediaAsset;
@class VEProject;

/* Clipboard bridge for timeline clips (SPEC 12 copy/paste). Clips travel
 * as serialized plist data under a custom pasteboard type, so every read
 * yields fresh deep copies and nothing on the board aliases live model
 * objects. Lives in its own pair because it is the only Commands file
 * that needs AppKit (NSPasteboard). */
extern NSString * const VETimelinePasteboardType;

@interface VETimelinePasteboard : NSObject

/* Uses another pasteboard than the general one, so that tests that run at
 * the same time do not paste each other's clips; nil goes back. */
+ (void)setPasteboardName:(NSString *)name;

/* Serializes the given clips onto the general pasteboard, and with them
 * the media they use, so that they can go into another project. */
+ (void)copyClips:(NSArray<VEClip *> *)clips
      fromProject:(VEProject *)project;

/* The clips alone, for use within their own project. */
+ (void)copyClips:(NSArray<VEClip *> *)clips;

/* Fresh deep copies of whatever clips are on the board, or an empty
 * array when the board holds none of ours. */
+ (NSArray<VEClip *> *)clipsFromPasteboard;

/* The same for pasting into a project. What the project does not have yet
 * is put into newAssets and has to be added with the clips; clips of a file
 * it already knows use that one. A clip whose media is neither in the
 * project nor on the board is left out: it could only break the film. */
+ (NSArray<VEClip *> *)clipsForProject:(VEProject *)project
                             newAssets:(NSArray<VEMediaAsset *> **)newAssets;

@end
