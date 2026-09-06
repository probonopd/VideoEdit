/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Project-wide output geometry and frame rate. Every derived quantity
 * (timeline duration in frames, export profile) reads from here so a single
 * settings change stays consistent everywhere. */
@interface VEProjectSettings : NSObject <NSCopying>

@property (nonatomic, assign) double fps;
@property (nonatomic, assign) int width;
@property (nonatomic, assign) int height;

+ (instancetype)defaultSettings;
+ (instancetype)settingsWithSerializedRepresentation:(NSDictionary *)dict;
- (NSDictionary *)serializedRepresentation;

@end
