/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimelinePasteboard.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import <AppKit/AppKit.h>

NSString * const VETimelinePasteboardType = @"org.gershwin.videoclip";

static NSString * const kClipsKey = @"clips";
static NSString * const kAssetsKey = @"assets";

@implementation VETimelinePasteboard

static NSString *pasteboardName = nil;

+ (void)setPasteboardName:(NSString *)name
{
  [pasteboardName autorelease];
  pasteboardName = [name copy];
}

+ (NSPasteboard *)pasteboard
{
  return pasteboardName == nil ? [NSPasteboard generalPasteboard]
    : [NSPasteboard pasteboardWithName: pasteboardName];
}

+ (void)copyClips:(NSArray<VEClip *> *)clips
{
  [self copyClips: clips fromProject: nil];
}

+ (void)copyClips:(NSArray<VEClip *> *)clips
      fromProject:(VEProject *)project
{
  if (clips == nil || [clips count] == 0)
    return;

  NSMutableArray *dicts =
    [NSMutableArray arrayWithCapacity:[clips count]];
  for (VEClip *c in clips)
    [dicts addObject:[c serializedRepresentation]];

  NSSet<NSString *> *used = [NSSet setWithArray:
    [[clips valueForKey: @"assetID"] filteredArrayUsingPredicate:
      [NSPredicate predicateWithBlock: ^BOOL(id assetID, NSDictionary *b) {
        (void)b;
        return assetID != [NSNull null];
      }]]];
  NSMutableArray *assets = [NSMutableArray array];
  for (VEMediaAsset *asset in project.assets)
    if ([used containsObject: asset.uniqueID])
      [assets addObject: [asset serializedRepresentation]];

  NSData *data =
    [NSPropertyListSerialization dataWithPropertyList:@{ kClipsKey: dicts, kAssetsKey: assets }
                                               format:NSPropertyListXMLFormat_v1_0
                                              options:0
                                                error:NULL];
  if (data == nil)
    return;

  NSPasteboard *pb = [self pasteboard];
  [pb declareTypes:@[ VETimelinePasteboardType ] owner:nil];
  [pb setData:data forType:VETimelinePasteboardType];
}

/* What +copyClips:fromProject: put on the board, or nil. */
+ (NSDictionary *)contents
{
  NSData *data = [[self pasteboard]
                   dataForType: VETimelinePasteboardType];
  if (data == nil)
    return nil;
  NSDictionary *contents =
    [NSPropertyListSerialization propertyListWithData:data
                                              options:NSPropertyListImmutable
                                               format:NULL
                                                error:NULL];
  if (![contents isKindOfClass: [NSDictionary class]]
      || ![contents[kClipsKey] isKindOfClass: [NSArray class]]
      || ![contents[kAssetsKey] isKindOfClass: [NSArray class]])
    return nil;
  return contents;
}

+ (NSArray<VEClip *> *)clipsFromPasteboard
{
  NSArray *pl = [self contents][kClipsKey];
  if (pl == nil)
    return @[];

  /* Deserialization builds brand new clip objects, which is exactly the
     deep-copy independence paste should have. They get names of their own
     too: with the ID of the copied clip, a change to the pasted one would
     land on the original. */
  NSMutableArray *out =
    [NSMutableArray arrayWithCapacity:[pl count]];
  for (NSDictionary *d in pl)
    {
      if ([d isKindOfClass:[NSDictionary class]] == NO)
        continue;
      VEClip *clip =
        [[VEClip clipWithSerializedRepresentation:d] autorelease];
      clip.uniqueID = [[NSUUID UUID] UUIDString];
      [out addObject:clip];
    }
  return out;
}

+ (NSArray<VEClip *> *)clipsForProject:(VEProject *)project
                             newAssets:(NSArray<VEMediaAsset *> **)newAssets
{
  NSMutableArray<VEMediaAsset *> *added = [NSMutableArray array];
  /* Media on the board -> the ID it has in the project. */
  NSMutableDictionary<NSString *, NSString *> *known =
    [NSMutableDictionary dictionary];
  for (NSDictionary *entry in [self contents][kAssetsKey])
    {
      VEMediaAsset *asset =
        [[VEMediaAsset assetWithSerializedRepresentation: entry] autorelease];
      VEMediaAsset *same = [project assetWithID: asset.uniqueID];
      for (VEMediaAsset *other in project.assets)
        if (same == nil && asset.fileURL != nil
            && [other.fileURL.path isEqualToString: asset.fileURL.path])
          same = other;
      if (same == nil)
        [added addObject: asset];
      known[asset.uniqueID] = (same ?: asset).uniqueID;
    }

  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (VEClip *clip in [self clipsFromPasteboard])
    {
      if (clip.assetID != nil && known[clip.assetID] != nil)
        clip.assetID = known[clip.assetID];
      else if (clip.assetID != nil && [project assetWithID: clip.assetID] == nil)
        continue;
      [clips addObject: clip];
    }
  *newAssets = added;
  return clips;
}

@end
