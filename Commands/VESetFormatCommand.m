/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESetFormatCommand.h"
#import "VEClip+Frame.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"

@implementation VESetFormatCommand
{
  VEProject *_project;
  NSSize _size;
  double _fps;
  NSSize _sizeBefore;
  double _fpsBefore;
  NSMutableDictionary<NSString *, NSDictionary *> *_clipsBefore;
}

- (instancetype)initWithProject:(VEProject *)project
                      frameSize:(NSSize)frameSize
                            fps:(double)fps
                           name:(NSString *)name
{
  self = [super initWithName: name];
  if (self != nil)
    {
      _project = project;
      _size = frameSize;
      _fps = fps;
      _clipsBefore = [NSMutableDictionary new];
    }
  return self;
}

- (void)dealloc
{
  [_clipsBefore release];
  [super dealloc];
}

- (BOOL)isValid
{
  return _project != nil && _fps >= 0.0
    && _size.width >= 0.0 && _size.height >= 0.0;
}

- (BOOL)execute
{
  VEProjectSettings *settings = _project.settings;
  _sizeBefore = NSMakeSize(settings.width, settings.height);
  _fpsBefore = settings.fps;
  [_clipsBefore removeAllObjects];

  if (_fps > 0.0)
    settings.fps = _fps;
  if (NSIsEmptyRect(NSMakeRect(0, 0, _size.width, _size.height))
      || NSEqualSizes(_size, _sizeBefore))
    return YES;
  settings.width = (int)_size.width;
  settings.height = (int)_size.height;
  for (VEClip *clip in [_project.timeline allClips])
    {
      VEMediaAsset *asset = [_project assetWithID: clip.assetID];
      _clipsBefore[clip.uniqueID] = [clip serializedRepresentation];
      [clip adaptFromFrame: _sizeBefore toFrame: _size
           ofPictureOfSize: NSMakeSize(asset.width, asset.height)];
    }
  return YES;
}

- (void)undo
{
  _project.settings.width = (int)_sizeBefore.width;
  _project.settings.height = (int)_sizeBefore.height;
  _project.settings.fps = _fpsBefore;
  for (NSString *clipID in _clipsBefore)
    [[_project.timeline clipWithID: clipID]
      restoreFromSerializedRepresentation: _clipsBefore[clipID]];
}

@end
