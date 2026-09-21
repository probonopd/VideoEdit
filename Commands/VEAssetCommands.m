/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAssetCommands.h"

#import "VEProject.h"
#import "VEMediaAsset.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEKeyframes.h"
#import "VEClipStateCommand.h"

#pragma mark - VEAddAssetsCommand

@implementation VEAddAssetsCommand
{
  VEProject *_project;
  NSArray<VEMediaAsset *> *_assets;
}

- (instancetype)initWithProject:(VEProject *)project
                         assets:(NSArray<VEMediaAsset *> *)assets
{
  self = [super initWithName:_(@"Import Media")];
  if (self != nil)
    {
      _project = project;
      _assets = [assets copy];
    }
  return self;
}

- (void)dealloc
{
  [_assets release];
  [super dealloc];
}

- (BOOL)isValid
{
  if (_project == nil || [_assets count] == 0)
    return NO;
  for (VEMediaAsset *asset in _assets)
    {
      if (asset.uniqueID == nil)
        return NO;
      if ([_project assetWithID:asset.uniqueID] != nil)
        return NO;
    }
  return YES;
}

- (BOOL)execute
{
  if ([self isValid] == NO)
    return NO;
  for (VEMediaAsset *asset in _assets)
    [_project addAsset:asset];
  return YES;
}

- (void)undo
{
  for (VEMediaAsset *asset in _assets)
    [_project forceRemoveAsset:asset.uniqueID];
}

@end

#pragma mark - VERemoveAssetsCommand

@implementation VERemoveAssetsCommand
{
  VEProject *_project;
  NSArray<NSString *> *_assetIDs;
  NSArray *_capturedAssets;
  /* The clips that used the media, with the track each sat on, so undo
   * brings back the cut as well as the media. */
  NSArray<NSDictionary *> *_capturedClips;
}

- (instancetype)initWithProject:(VEProject *)project
                       assetIDs:(NSArray<NSString *> *)assetIDs
{
  self = [super initWithName:_(@"Remove Media")];
  if (self != nil)
    {
      _project = project;
      _assetIDs = [assetIDs copy];
    }
  return self;
}

- (void)dealloc
{
  [_assetIDs release];
  [_capturedAssets release];
  [_capturedClips release];
  [super dealloc];
}

- (BOOL)execute
{
  if (_project == nil || [_assetIDs count] == 0)
    return NO;

  /* Atomicity: everything must exist before anything is removed. */
  NSMutableArray *captured = [NSMutableArray array];
  for (NSString *assetID in _assetIDs)
    {
      VEMediaAsset *asset = [_project assetWithID:assetID];
      if (asset == nil)
        return NO;
      [captured addObject:[asset serializedRepresentation]];
    }

  [_capturedAssets release];
  _capturedAssets = [captured retain];

  NSMutableArray<NSDictionary *> *clips = [NSMutableArray array];
  for (VEClip *clip in [_project.timeline allClips])
    {
      if (clip.assetID == nil
          || ![_assetIDs containsObject: clip.assetID])
        continue;
      VETrack *track =
        [_project.timeline trackContainingClipID: clip.uniqueID];
      if (track == nil)
        continue;
      [clips addObject: @{ @"track": track.uniqueID,
                           @"clip": [clip serializedRepresentation] }];
    }
  [_capturedClips release];
  _capturedClips = [clips copy];

  for (NSString *assetID in _assetIDs)
    [_project forceRemoveAsset:assetID];
  return YES;
}

- (void)undo
{
  for (NSDictionary *dict in _capturedAssets)
    {
      VEMediaAsset *asset =
        [VEMediaAsset assetWithSerializedRepresentation:dict];
      [_project addAsset:asset];
      [asset release];            // factory returns a +1 object
    }
  for (NSDictionary *record in _capturedClips)
    {
      VETrack *track =
        [_project.timeline trackWithID: record[@"track"]];
      if (track == nil)
        continue;
      VEClip *clip =
        [VEClip clipWithSerializedRepresentation: record[@"clip"]];
      [track addClip: clip];
      [clip release];             // factory returns a +1 object
    }
}

- (void)redo
{
  for (NSString *assetID in _assetIDs)
    [_project forceRemoveAsset:assetID];
}

@end

#pragma mark - VERenameAssetCommand

@implementation VESetSubtitlesCommand
{
  VEProject *_project;
  NSArray *_subtitles;
  NSArray *_previous;
}

- (instancetype)initWithProject:(VEProject *)project
                      subtitles:(NSArray *)subtitles
                           name:(NSString *)name
{
  self = [super initWithName: name ?: @"Subtitles"];
  if (self != nil)
    {
      _project = project;
      _subtitles = [subtitles copy];
    }
  return self;
}

- (void)dealloc
{
  [_subtitles release];
  [_previous release];
  [super dealloc];
}

- (BOOL)execute
{
  if (_project == nil)
    return NO;
  if (_previous == nil)
    _previous = [[_project subtitles] copy];
  [_project setSubtitles: _subtitles];
  return YES;
}

- (void)undo
{
  [_project setSubtitles: _previous];
}

- (void)redo
{
  [_project setSubtitles: _subtitles];
}

@end

@implementation VERenameAssetCommand
{
  VEProject *_project;
  NSString *_assetID;
  NSString *_newName;
  NSString *_oldName;
}

- (instancetype)initWithProject:(VEProject *)project
                        assetID:(NSString *)assetID
                        newName:(NSString *)newName
{
  self = [super initWithName:_(@"Rename Media")];
  if (self != nil)
    {
      _project = project;
      _assetID = [assetID copy];
      _newName = [newName copy];
    }
  return self;
}

- (void)dealloc
{
  [_assetID release];
  [_newName release];
  [_oldName release];
  [super dealloc];
}

- (BOOL)execute
{
  VEMediaAsset *asset = [_project assetWithID:_assetID];
  if (asset == nil || _newName == nil)
    return NO;

  if (_oldName == nil)
    _oldName = [asset.name retain];
  asset.name = _newName;
  return YES;
}

- (void)undo
{
  VEMediaAsset *asset = [_project assetWithID:_assetID];
  if (asset != nil && _oldName != nil)
    asset.name = _oldName;
}

- (void)redo
{
  VEMediaAsset *asset = [_project assetWithID:_assetID];
  if (asset != nil)
    asset.name = _newName;
}

@end

#pragma mark - VEApplyMotionPresetCommand

/* Keyframe values the presets write. Positions are pixel offsets added to
 * the centered full-frame rect by the compositor, so pan distances read
 * naturally at any project resolution. */
static const double kZoomAmount = 1.2;
static const double kPanPixels = 60.0;

@implementation VEApplyMotionPresetCommand
{
  VECommand *_inner;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                          preset:(VEMotionPreset)preset
{
  NSString *name = @"Apply Motion";
  self = [super initWithName:name];
  if (self == nil)
    return self;

  void (^mutation)(VEClip *clip) = nil;
  switch (preset)
    {
      case VEMotionPresetNone:
        name = @"Remove Motion";
        mutation = ^(VEClip *clip)
        {
          for (VEKeyframes *track in @[ clip.scaleKeyframes,
                                        clip.positionXKeyframes,
                                        clip.positionYKeyframes ])
            {
              for (NSNumber *t in [track keyTimes])
                [track removeValueAtTime:[t doubleValue]];
            }
        };
        break;

      case VEMotionPresetZoomIn:
        name = @"Zoom In Motion";
        mutation = ^(VEClip *clip)
        {
          double d = clip.timelineDuration;
          [clip.scaleKeyframes setValue:1.0 atTime:0.0];
          [clip.scaleKeyframes setValue:kZoomAmount atTime:d];
        };
        break;

      case VEMotionPresetZoomOut:
        name = @"Zoom Out Motion";
        mutation = ^(VEClip *clip)
        {
          double d = clip.timelineDuration;
          [clip.scaleKeyframes setValue:kZoomAmount atTime:0.0];
          [clip.scaleKeyframes setValue:1.0 atTime:d];
        };
        break;

      case VEMotionPresetPanLeft:
        name = @"Pan Left Motion";
        mutation = ^(VEClip *clip)
        {
          double d = clip.timelineDuration;
          [clip.positionXKeyframes setValue:kPanPixels atTime:0.0];
          [clip.positionXKeyframes setValue:-kPanPixels atTime:d];
        };
        break;

      case VEMotionPresetPanRight:
        name = @"Pan Right Motion";
        mutation = ^(VEClip *clip)
        {
          double d = clip.timelineDuration;
          [clip.positionXKeyframes setValue:-kPanPixels atTime:0.0];
          [clip.positionXKeyframes setValue:kPanPixels atTime:d];
        };
        break;
    }

  _inner = [[VEClipStateCommand alloc] initWithTimeline:timeline
                                                 clipID:clipID
                                                   name:name
                                               mutation:mutation];
  return self;
}

- (void)dealloc
{
  [_inner release];
  [super dealloc];
}

- (NSString *)name
{
  return _inner.name;
}

- (BOOL)execute
{
  return [_inner execute];
}

- (void)undo
{
  [_inner undo];
}

- (void)redo
{
  [_inner redo];
}

@end
