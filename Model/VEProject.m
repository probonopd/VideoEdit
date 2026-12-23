/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProject.h"
#import "VEEffect.h"
#import "VEPreferences.h"
#import "VESafeFile.h"
#import "VESubtitle.h"

/* 2 adds the subtitles of the film; a project of version 1 has none and
 * opens unchanged. */
NSInteger const kVEProjectVersion = 2;
NSString * const kVEProjectVersionKey = @"project-version";
NSString * const VEProjectFileType = @"com.videoedit.veproject";
NSString * const VEProjectErrorDomain = @"VEProjectErrorDomain";
NSString * const VEProjectMediaFolder = @"Media";

/* Where media below the project's own folder is, seen from the project. */
static NSString * const kRelativePathKey = @"relative-path";

/* A copy of a project's plist in which the block has changed every
 * dictionary that names a file: the media and the effects that read one. */
static id PlistWithFiles(id plist, void (^change)(NSMutableDictionary *entry,
                                                  NSString *key))
{
  if ([plist isKindOfClass: [NSArray class]])
    {
      NSMutableArray *copy = [NSMutableArray arrayWithCapacity: [plist count]];
      for (id value in plist)
        [copy addObject: PlistWithFiles(value, change)];
      return copy;
    }
  if (![plist isKindOfClass: [NSDictionary class]])
    return plist;
  NSMutableDictionary *copy =
    [NSMutableDictionary dictionaryWithCapacity: [plist count]];
  for (id key in plist)
    copy[key] = PlistWithFiles(plist[key], change);
  if ([copy[@"file-path"] isKindOfClass: [NSString class]])
    change(copy, @"file-path");
  else if (copy[@"effect-id"] != nil
           && [copy[@"file"] isKindOfClass: [NSString class]])
    change(copy, @"file");
  return copy;
}

/* The place of a file named in a project that was read from a folder. */
static NSString *PathInFolder(NSString *path, NSString *relative,
                              NSNumber *size, NSString *folder)
{
  if (![path isAbsolutePath])
    return [folder stringByAppendingPathComponent: path];
  NSFileManager *fm = [NSFileManager defaultManager];
  if ([fm fileExistsAtPath: path])
    return path;
  NSString *name = [path lastPathComponent];
  NSMutableArray<NSString *> *places = [NSMutableArray arrayWithObjects:
    name, [VEProjectMediaFolder stringByAppendingPathComponent: name], nil];
  if ([relative isKindOfClass: [NSString class]])
    [places insertObject: relative atIndex: 0];
  for (NSString *place in places)
    {
      NSString *candidate = [folder stringByAppendingPathComponent: place];
      BOOL isFolder = NO;
      if (![fm fileExistsAtPath: candidate isDirectory: &isFolder] || isFolder)
        continue;
      /* Another file may have the same name. */
      unsigned long long found =
        [[fm attributesOfItemAtPath: [candidate stringByResolvingSymlinksInPath]
                              error: NULL] fileSize];
      if ([size unsignedLongLongValue] == 0
          || found == [size unsignedLongLongValue])
        return candidate;
    }
  return path;
}

/* In the headers of GNUstep after its release 1.31.1 only; asked for when
 * the project is read. */
@interface NSData (VEReadWithError)
+ (id)dataWithContentsOfURL:(NSURL *)url
                    options:(NSUInteger)options
                      error:(NSError **)error;
@end

@implementation VEProject
{
  NSMutableArray<VESubtitle *> *_subtitles;
  NSDictionary *_spokenCorrections;
}

@synthesize spokenCorrections = _spokenCorrections;

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      /* A new film starts in the format the user works in. */
      _settings = [[[VEPreferences sharedPreferences] settingsForNewProject]
                    copy];
      _metadata = [[VEProjectMetadata alloc] init];
      _assets = [NSMutableArray new];
      _timeline = [[VETimeline alloc] init];
      _timeline.owner = (id<VETimelineOwner>)self;
    }
  return self;
}

- (void)addSubtitle:(VESubtitle *)subtitle
{
  if (subtitle == nil)
    return;
  if (_subtitles == nil)
    _subtitles = [NSMutableArray new];
  [_subtitles addObject: subtitle];
  /* Kept in the order they are shown, so writing an SRT is a walk. */
  [_subtitles sortUsingComparator: ^NSComparisonResult (id a, id b) {
    double first = [(VESubtitle *)a startTime];
    double second = [(VESubtitle *)b startTime];
    if (first < second)
      return NSOrderedAscending;
    if (first > second)
      return NSOrderedDescending;
    return NSOrderedSame;
  }];
}

- (void)removeSubtitleWithID:(NSString *)subtitleID
{
  if (subtitleID == nil)
    return;
  for (VESubtitle *subtitle in [[_subtitles copy] autorelease])
    if ([subtitle.uniqueID isEqualToString: subtitleID])
      [_subtitles removeObject: subtitle];
}

- (void)setSubtitles:(NSArray<VESubtitle *> *)subtitles
{
  [_subtitles release];
  _subtitles = [[NSMutableArray alloc] init];
  for (VESubtitle *subtitle in subtitles)
    [self addSubtitle: subtitle];
}

- (NSArray<VESubtitle *> *)subtitles
{
  return _subtitles ?: @[];
}

- (void)dealloc
{
  [_settings release];
  [_subtitles release];
  [_spokenCorrections release];
  [_metadata release];
  [_assets release];
  _timeline.owner = nil;
  [_timeline release];
  [super dealloc];
}

- (void)setTimeline:(VETimeline *)timeline
{
  if (timeline == _timeline)
    return;
  _timeline.owner = nil;
  [_timeline release];
  _timeline = [timeline retain];
  _timeline.owner = (id<VETimelineOwner>)self;
}

- (void)addAsset:(VEMediaAsset *)asset
{
  if (asset != nil)
    [_assets addObject: asset];
}

- (VEMediaAsset *)assetWithID:(NSString *)assetID
{
  if (assetID == nil)
    return nil;
  for (VEMediaAsset *a in _assets)
    {
      if ([a.uniqueID isEqualToString: assetID])
        return a;
    }
  return nil;
}

- (BOOL)timelineReferencesAsset:(NSString *)assetID
{
  for (VEClip *c in _timeline.allClips)
    {
      if (c.assetID != nil && [c.assetID isEqualToString: assetID])
        return YES;
    }
  return NO;
}

- (BOOL)removeAsset:(NSString *)assetID error:(NSError **)error
{
  VEMediaAsset *asset = [self assetWithID: assetID];
  if (asset == nil)
    {
      if (error != NULL)
        *error = [NSError errorWithDomain: VEProjectErrorDomain
                                     code: VEProjectErrorUnknownAsset
                                 userInfo:
                    @{ NSLocalizedDescriptionKey:
                         _(@"The media is not part of this project.") }];
      return NO;
    }
  if ([self timelineReferencesAsset: assetID])
    {
      /* silent removal would leave clips pointing at nothing (SPEC 6) */
      if (error != NULL)
        *error = [NSError errorWithDomain: VEProjectErrorDomain
                                     code: VEProjectErrorAssetInUse
                                 userInfo:
                    @{ NSLocalizedDescriptionKey:
                         _(@"This media is still used on the timeline.") }];
      return NO;
    }
  [_assets removeObject: asset];
  return YES;
}

- (BOOL)forceRemoveAsset:(NSString *)assetID
{
  VEMediaAsset *asset = [self assetWithID: assetID];
  if (asset == nil)
    return NO;

  /* drop dependent clips first so the timeline never references a missing
   * asset, even transiently */
  NSMutableArray<VEClip *> *dependent = [NSMutableArray array];
  for (VEClip *c in _timeline.allClips)
    {
      if (c.assetID != nil && [c.assetID isEqualToString: assetID])
        [dependent addObject: c];
    }
  for (VEClip *c in dependent)
    [_timeline dropClipWithID: c.uniqueID];

  [_assets removeObject: asset];
  return YES;
}

- (BOOL)hasMissingAssets
{
  for (VEMediaAsset *a in _assets)
    {
      if (a.fileURL != nil && a.fileExists == NO)
        return YES;
    }
  return NO;
}

- (NSArray<VEMediaAsset *> *)missingAssets
{
  NSMutableArray *missing = [NSMutableArray array];
  for (VEMediaAsset *a in _assets)
    {
      if (a.fileURL != nil && a.fileExists == NO)
        [missing addObject: a];
    }
  return missing;
}

- (NSArray<NSString *> *)missingEffectFiles
{
  NSMutableArray<NSString *> *missing = [NSMutableArray array];
  for (VEClip *clip in [_timeline allClips])
    for (VEEffect *effect in clip.effects)
      if ([effect.filePath length] > 0
          && ![missing containsObject: effect.filePath]
          && ![[NSFileManager defaultManager]
                fileExistsAtPath: effect.filePath])
        [missing addObject: effect.filePath];
  return missing;
}

- (BOOL)relinkAsset:(VEMediaAsset *)asset withURL:(NSURL *)newURL
{
  if (asset == nil || newURL == nil)
    return NO;
  if ([[NSFileManager defaultManager] fileExistsAtPath: newURL.path] == NO)
    return NO;
  asset.fileURL = newURL;
  /* It may be another version of the file. */
  asset.fileSizeBytes = [[[NSFileManager defaultManager]
    attributesOfItemAtPath: [newURL.path stringByResolvingSymlinksInPath]
                     error: NULL] fileSize];
  return YES;
}

- (NSArray<NSURL *> *)mediaFileURLs
{
  NSMutableSet<NSURL *> *urls = [NSMutableSet set];
  for (VEMediaAsset *asset in _assets)
    {
      if (asset.fileURL != nil)
        [urls addObject: asset.fileURL];
    }
  return [urls allObjects];
}

- (NSDictionary *)plistRepresentation
{
  NSMutableArray *assetList =
    [NSMutableArray arrayWithCapacity: [_assets count]];
  for (VEMediaAsset *a in _assets)
    [assetList addObject: [a serializedRepresentation]];

  NSMutableArray *subtitleList =
    [NSMutableArray arrayWithCapacity: [_subtitles count]];
  for (VESubtitle *subtitle in _subtitles)
    [subtitleList addObject: [subtitle serializedRepresentation]];

  NSMutableDictionary *plist = [NSMutableDictionary dictionary];
  if ([_spokenCorrections count] > 0)
    plist[@"spoken-corrections"] = _spokenCorrections;
  [plist addEntriesFromDictionary:
         @{ kVEProjectVersionKey: @(kVEProjectVersion),
            @"settings": [_settings serializedRepresentation],
            @"metadata": [_metadata serializedRepresentation],
            @"assets": assetList,
            @"subtitles": subtitleList,
            @"timeline": [_timeline serializedRepresentation] }];
  return plist;
}

- (NSDictionary *)plistRepresentationWithFiles:
    (NSString *(^)(NSString *path))nameOfFile
{
  return PlistWithFiles([self plistRepresentation],
    ^(NSMutableDictionary *entry, NSString *key) {
      entry[key] = nameOfFile(entry[key]);
      [entry removeObjectForKey: @"thumbnail-path"];
      [entry removeObjectForKey: @"proxy-path"];
    });
}

+ (instancetype)projectWithPlist:(NSDictionary *)plist
{
  /* Whoever asks owns it, as with all these methods of the model that read
   * something; their parts go to the owner here. */
  VEProject *p = [[self alloc] init];
  if ([plist isKindOfClass: [NSDictionary class]] == NO)
    return p;

  id settingsDict = plist[@"settings"];
  if ([settingsDict isKindOfClass: [NSDictionary class]])
    p.settings = [[VEProjectSettings
      settingsWithSerializedRepresentation: settingsDict] autorelease];

  id metadataDict = plist[@"metadata"];
  if ([metadataDict isKindOfClass: [NSDictionary class]])
    p.metadata = [[VEProjectMetadata
      metadataWithSerializedRepresentation: metadataDict] autorelease];

  id timelineDict = plist[@"timeline"];
  if ([timelineDict isKindOfClass: [NSDictionary class]])
    p.timeline = [[VETimeline
      timelineWithSerializedRepresentation: timelineDict] autorelease];

  id assetDicts = plist[@"assets"];
  if ([assetDicts isKindOfClass: [NSArray class]])
    {
      for (NSDictionary *ad in assetDicts)
        [p addAsset: [[VEMediaAsset assetWithSerializedRepresentation: ad]
                       autorelease]];
    }

  /* Projects written before subtitles existed simply have none. */
  id subtitleDicts = plist[@"subtitles"];
  if ([subtitleDicts isKindOfClass: [NSArray class]])
    {
      for (NSDictionary *sd in subtitleDicts)
        {
          VESubtitle *subtitle =
            [VESubtitle subtitleWithSerializedRepresentation: sd];
          if (subtitle != nil)
            {
              [p addSubtitle: subtitle];
              [subtitle release];   /* factory returns a +1 object */
            }
        }
    }

  id corrections = plist[@"spoken-corrections"];
  if ([corrections isKindOfClass: [NSDictionary class]])
    {
      BOOL sound = YES;
      for (id words in [corrections allValues])
        sound = sound && [words isKindOfClass: [NSDictionary class]];
      if (sound)
        p.spokenCorrections = corrections;
    }

  return p;
}

- (BOOL)writeToURL:(NSURL *)url error:(NSError **)error
{
  /* Media that lies with the project is found again after both have moved. */
  NSString *folder = [[[url path] stringByDeletingLastPathComponent]
                       stringByAppendingString: @"/"];
  NSDictionary *plist = PlistWithFiles([self plistRepresentation],
    ^(NSMutableDictionary *entry, NSString *key) {
      if ([entry[key] hasPrefix: folder])
        entry[kRelativePathKey] = [entry[key] substringFromIndex: [folder length]];
    });

  /* XML format keeps project files inspectable and diffable (SPEC 39) */
  NSData *data =
    [NSPropertyListSerialization
      dataWithPropertyList: plist
                    format: NSPropertyListXMLFormat_v1_0
                   options: 0
                     error: error];
  if (data == nil)
    return NO;

  return [VESafeFile writeData: data toPath: [url path] error: error];
}

+ (instancetype)projectWithURL:(NSURL *)url error:(NSError **)error
{
  NSData *data = nil;
  if ([NSData respondsToSelector:
                @selector(dataWithContentsOfURL:options:error:)])
    data = [NSData dataWithContentsOfURL: url options: 0 error: error];
  else
    {
      /* The released GNUstep reads a file without giving a reason. */
      data = [NSData dataWithContentsOfFile: [url path]];
      if (data == nil && error != NULL)
        {
          BOOL exists = [[NSFileManager defaultManager]
                          fileExistsAtPath: [url path]];
          *error = [NSError errorWithDomain: NSCocoaErrorDomain
            code: exists ? NSFileReadUnknownError : NSFileReadNoSuchFileError
            userInfo: @{ NSFilePathErrorKey: [url path] }];
        }
    }
  if (data == nil)
    return nil;

  NSError *parseError = nil;
  id plist = [NSPropertyListSerialization
                propertyListWithData: data
                options: NSPropertyListImmutable
                format: NULL
                error: &parseError];
  if (plist == nil)
    {
      if (error != NULL)
        *error = [NSError errorWithDomain: VEProjectErrorDomain
                                     code: VEProjectErrorBadFormat
                                 userInfo:
                    @{ NSLocalizedDescriptionKey:
                         _(@"The file is damaged or not a VideoEdit project."),
                       NSUnderlyingErrorKey: parseError }];
      return nil;
    }
  if ([plist isKindOfClass: [NSDictionary class]] == NO)
    {
      if (error != NULL)
        *error = [NSError errorWithDomain: VEProjectErrorDomain
                                     code: VEProjectErrorBadFormat
                                 userInfo:
                    @{ NSLocalizedDescriptionKey:
                         _(@"The file is not a VideoEdit project.") }];
      return nil;
    }

  /* The version decides whether this build understands the file at all:
   * a project from a newer VideoEdit may carry things that would be
   * dropped silently when it is saved again. */
  NSNumber *version = [(NSDictionary *)plist objectForKey: kVEProjectVersionKey];
  if (![version isKindOfClass: [NSNumber class]])
    {
      if (error != NULL)
        *error = [NSError errorWithDomain: VEProjectErrorDomain
                                     code: VEProjectErrorBadFormat
                                 userInfo:
                    @{ NSLocalizedDescriptionKey:
                         _(@"The file is not a VideoEdit project.") }];
      return nil;
    }
  if ([version integerValue] > kVEProjectVersion)
    {
      if (error != NULL)
        *error = [NSError errorWithDomain: VEProjectErrorDomain
                                     code: VEProjectErrorBadFormat
                                 userInfo:
                    @{ NSLocalizedDescriptionKey:
                         _(@"This project was made with a newer version of "
                           @"VideoEdit and cannot be opened here.") }];
      return nil;
    }

  NSString *folder = [[url path] stringByDeletingLastPathComponent];
  return [self projectWithPlist: PlistWithFiles(plist,
    ^(NSMutableDictionary *entry, NSString *key) {
      entry[key] = PathInFolder(entry[key], entry[kRelativePathKey],
                                entry[@"file-size-bytes"], folder);
    })];
}

- (id)copyWithZone:(NSZone *)zone
{
  VEProject *copy = [[VEProject allocWithZone: zone] init];
  /* The setters let go of what -init made. */
  copy.settings = [[_settings copyWithZone: zone] autorelease];
  copy.metadata = [[_metadata copyWithZone: zone] autorelease];
  copy.timeline = [[_timeline copyWithZone: zone] autorelease];
  for (VEMediaAsset *a in _assets)
    [copy addAsset: [[a copyWithZone: zone] autorelease]];
  for (VESubtitle *subtitle in _subtitles)
    [copy addSubtitle: [[subtitle copyWithZone: zone] autorelease]];
  copy.spokenCorrections = _spokenCorrections;
  return copy;
}

@end
