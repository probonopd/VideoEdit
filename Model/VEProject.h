/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEMediaAsset.h"
#import "VEProjectSettings.h"
#import "VEProjectMetadata.h"
#import "VETimeline.h"

extern NSInteger const kVEProjectVersion;
extern NSString * const kVEProjectVersionKey;

extern NSString * const VEProjectFileType;

extern NSString * const VEProjectErrorDomain;

/* The folder beside an archived project that holds its media. */
extern NSString * const VEProjectMediaFolder;

typedef NS_ENUM(NSInteger, VEProjectError)
{
  VEProjectErrorUnknownAsset = 1,
  VEProjectErrorAssetInUse = 2,
  VEProjectErrorReadFailed = 3,
  VEProjectErrorBadFormat = 4
};

/* The document model: settings, media library, timeline (SPEC 5). Knows
 * how to persist itself as a versioned XML plist so the file format lives
 * with the data structures that define it (SPEC 30). */
@class VESubtitle;

@interface VEProject : NSObject <NSCopying>

@property (nonatomic, strong) VEProjectSettings *settings;

/* Subtitles of the finished film, in the order they are shown; they are
 * burned in on export and shown in the preview. */
@property (nonatomic, readonly, copy) NSArray<VESubtitle *> *subtitles;
/* What the user made of words that were recognized wrongly: by the ID of the
 * media, the texts by the key of the word (VESpokenWord). */
@property (nonatomic, copy) NSDictionary *spokenCorrections;
@property (nonatomic, strong) VEProjectMetadata *metadata;
@property (nonatomic, readonly, strong) NSMutableArray<VEMediaAsset *> *assets;
@property (nonatomic, strong) VETimeline *timeline;

- (void)addAsset:(VEMediaAsset *)asset;

/* Refuses to remove an asset still referenced by timeline clips (SPEC 6);
 * use forceRemoveAsset: in that case. */
- (BOOL)removeAsset:(NSString *)assetID error:(NSError **)error;

/* Removes the asset and every clip referencing it so nothing dangles. */
- (BOOL)forceRemoveAsset:(NSString *)assetID;

- (VEMediaAsset *)assetWithID:(NSString *)assetID;
- (BOOL)timelineReferencesAsset:(NSString *)assetID;

/* Missing asset tracking (SPEC 31). */
@property (nonatomic, readonly) BOOL hasMissingAssets;
@property (nonatomic, readonly) NSArray<VEMediaAsset *> *missingAssets;

/* The files that effects read, such as LUTs, which are not there. */
- (NSArray<NSString *> *)missingEffectFiles;
/* Relinks asset to newURL and returns YES on success. */
- (BOOL)relinkAsset:(VEMediaAsset *)asset withURL:(NSURL *)newURL;

/* Returns all unique media file URLs referenced by this project's assets. */
- (NSArray<NSURL *> *)mediaFileURLs;

/* Versioned plist round trip. */
- (void)addSubtitle:(VESubtitle *)subtitle;
- (void)removeSubtitleWithID:(NSString *)subtitleID;
- (void)setSubtitles:(NSArray<VESubtitle *> *)subtitles;

+ (instancetype)projectWithPlist:(NSDictionary *)plist;
- (NSDictionary *)plistRepresentation;

/* The same for a project that goes to another machine: every file it uses
 * is named as the block says, and what only this machine has made from them
 * (previews, proxies) is left out. */
- (NSDictionary *)plistRepresentationWithFiles:
    (NSString *(^)(NSString *path))nameOfFile;

/* A file that is named relative to the project is looked for beside it, and
 * so is media that moved together with the project. */
- (BOOL)writeToURL:(NSURL *)url error:(NSError **)error;
+ (instancetype)projectWithURL:(NSURL *)url error:(NSError **)error;

@end
