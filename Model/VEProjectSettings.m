/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProjectSettings.h"

@implementation VEProjectSettings

+ (instancetype)defaultSettings
{
  /* Full HD / 30fps is the least surprising starting point for consumer
   * projects; users change it in project properties if needed */
  VEProjectSettings *s = [[self alloc] init];
  s.fps = 30.0;
  s.width = 1920;
  s.height = 1080;
  s.defaultImageDuration = 5.0;
  s.gpuAccelerationType = VEExportGpuTypeAuto;
  return s;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _fps = 30.0;
      _width = 1920;
      _height = 1080;
      _defaultImageDuration = 5.0;
      _gpuAccelerationType = VEExportGpuTypeAuto;
    }
  return self;
}

+ (instancetype)settingsWithSerializedRepresentation:(NSDictionary *)dict
{
  VEProjectSettings *s = [[self alloc] init];
  if (dict != nil)
    {
      s.fps = [dict[@"fps"] doubleValue];
      s.width = [dict[@"width"] intValue];
      s.height = [dict[@"height"] intValue];
      s.defaultImageDuration = [dict[@"defaultImageDuration"] doubleValue];
      s.gpuAccelerationType = [dict[@"gpuAccelerationType"] integerValue];
    }
  return s;
}

- (NSDictionary *)serializedRepresentation
{
  return @{ @"fps": @(_fps),
            @"width": @(_width),
            @"height": @(_height),
            @"defaultImageDuration": @(_defaultImageDuration),
            @"gpuAccelerationType": @(_gpuAccelerationType) };
}

- (id)copyWithZone:(NSZone *)zone
{
  VEProjectSettings *copy = [[VEProjectSettings allocWithZone: zone] init];
  copy->_fps = _fps;
  copy->_width = _width;
  copy->_height = _height;
  copy->_defaultImageDuration = _defaultImageDuration;
  copy->_gpuAccelerationType = _gpuAccelerationType;
  return copy;
}

@end
