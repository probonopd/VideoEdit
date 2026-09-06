/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEProxyManager.h"

typedef NS_ENUM(NSInteger, VEExportGpuType)
{
  VEExportGpuTypeNone = 0,
  VEExportGpuTypeAuto,
  VEExportGpuTypeVAAPI,
  VEExportGpuTypeNVENC,
  VEExportGpuTypeAMF
};

typedef NS_ENUM(NSInteger, VEExportCodec)
{
  VEExportCodecH264 = 0,
  VEExportCodecH265,
  VEExportCodecVP9,
  VEExportCodecAV1
};

/* Project-wide output geometry and frame rate. Every derived quantity
 * (timeline duration in frames, export profile) reads from here so a single
 * settings change stays consistent everywhere. */
@interface VEProjectSettings : NSObject <NSCopying>

@property (nonatomic, assign) double fps;
@property (nonatomic, assign) int width;
@property (nonatomic, assign) int height;
@property (nonatomic, assign) double defaultImageDuration;
@property (nonatomic, assign) VEProxyMode proxyMode;
@property (nonatomic, assign) VEExportGpuType gpuAccelerationType;
@property (nonatomic, assign) VEExportCodec codec;
@property (nonatomic, assign) NSInteger videoBitrate;
@property (nonatomic, assign) NSInteger audioBitrate;
@property (nonatomic, assign) NSInteger gopSize;

+ (instancetype)defaultSettings;
+ (instancetype)settingsWithSerializedRepresentation:(NSDictionary *)dict;
- (NSDictionary *)serializedRepresentation;

@end
