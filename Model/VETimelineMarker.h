/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

@interface VETimelineMarker : NSObject <NSCopying>

@property (nonatomic, assign) double time;
@property (nonatomic, copy) NSString *label;
@property (nonatomic, retain) NSColor *color;
@property (nonatomic, copy) NSString *uniqueID;

+ (instancetype)markerWithTime:(double)time label:(NSString *)label color:(NSColor *)color;

- (NSDictionary *)serializedRepresentation;
+ (instancetype)markerWithSerializedRepresentation:(NSDictionary *)dict;

@end
