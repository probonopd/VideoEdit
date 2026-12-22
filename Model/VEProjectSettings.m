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
  s.proxyMode = VEProxyModeAutomatic;
  s.gpuAccelerationType = VEExportGpuTypeAuto;
  s.codec = VEExportCodecH264;
  s.videoBitrate = 8000;
  s.audioBitrate = 192;
  s.gopSize = 12;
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
      _proxyMode = VEProxyModeAutomatic;
      _gpuAccelerationType = VEExportGpuTypeAuto;
      _codec = VEExportCodecH264;
      _videoBitrate = 8000;
      _audioBitrate = 192;
      _gopSize = 12;
    }
  return self;
}

+ (instancetype)settingsWithSerializedRepresentation:(NSDictionary *)dict
{
  /* What the file does not have, or has as zero, keeps the default from
   * -init: a film without a size or a frame rate cannot be shown at all. */
  VEProjectSettings *s = [[self alloc] init];
  for (NSString *key in @[ @"fps", @"width", @"height",
                           @"defaultImageDuration", @"videoBitrate",
                           @"audioBitrate", @"gopSize" ])
    {
      if ([dict[key] doubleValue] > 0.0)
        [s setValue: dict[key] forKey: key];
    }
  for (NSString *key in @[ @"proxyMode", @"gpuAccelerationType", @"codec" ])
    {
      if (dict[key] != nil)
        [s setValue: dict[key] forKey: key];
    }
  return s;
}

- (NSDictionary *)serializedRepresentation
{
  return @{ @"fps": @(_fps),
            @"width": @(_width),
            @"height": @(_height),
            @"defaultImageDuration": @(_defaultImageDuration),
            @"proxyMode": @(_proxyMode),
            @"gpuAccelerationType": @(_gpuAccelerationType),
            @"codec": @(_codec),
            @"videoBitrate": @(_videoBitrate),
            @"audioBitrate": @(_audioBitrate),
            @"gopSize": @(_gopSize) };
}

- (id)copyWithZone:(NSZone *)zone
{
  VEProjectSettings *copy = [[VEProjectSettings allocWithZone: zone] init];
  copy->_fps = _fps;
  copy->_width = _width;
  copy->_height = _height;
  copy->_defaultImageDuration = _defaultImageDuration;
  copy->_proxyMode = _proxyMode;
  copy->_gpuAccelerationType = _gpuAccelerationType;
  copy->_codec = _codec;
  copy->_videoBitrate = _videoBitrate;
  copy->_audioBitrate = _audioBitrate;
  copy->_gopSize = _gopSize;
  return copy;
}

@end
