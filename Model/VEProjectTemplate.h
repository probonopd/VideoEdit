/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEProjectSettings.h"
#import "VETrack.h"

@class VEProject;

typedef NS_ENUM(NSInteger, VETemplateTrackType)
{
  VETemplateTrackTypeVideo = 0,
  VETemplateTrackTypeAudio = 1
};

@interface VETemplateTrack : NSObject <NSCopying>

@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) VETrackKind kind;
@property (nonatomic, assign) VETemplateTrackType trackType;

+ (instancetype)trackWithName:(NSString *)name
                         kind:(VETrackKind)kind
                     trackType:(VETemplateTrackType)trackType;

@end

@interface VEProjectTemplate : NSObject <NSCopying>

@property (nonatomic, copy) NSString *templateID;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *templateDescription;
@property (nonatomic, copy) NSString *thumbnailName;

@property (nonatomic, assign) double fps;
@property (nonatomic, assign) int width;
@property (nonatomic, assign) int height;
@property (nonatomic, assign) double defaultImageDuration;

@property (nonatomic, readonly, copy) NSArray<VETemplateTrack *> *tracks;

- (void)addTrack:(VETemplateTrack *)track;

- (VEProject *)newProject;

+ (NSArray<VEProjectTemplate *> *)builtInTemplates;
+ (VEProjectTemplate *)templateWithID:(NSString *)templateID;

@end
