/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* One line of subtitle: when it comes up, when it goes away and what it
 * says. Subtitles belong to the project rather than to a clip, because
 * they are written against the finished film. */
@interface VESubtitle : NSObject <NSCopying>

@property (nonatomic, copy) NSString *uniqueID;
@property (nonatomic, assign) double startTime;
@property (nonatomic, assign) double endTime;
@property (nonatomic, copy) NSString *text;

+ (instancetype)subtitleWithStart:(double)start
                               end:(double)end
                              text:(NSString *)text;

+ (instancetype)subtitleWithSerializedRepresentation:(NSDictionary *)dict;
- (NSDictionary *)serializedRepresentation;

@end
