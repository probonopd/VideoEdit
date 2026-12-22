/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEAudioEffect;
@class VEClip;
@class VEEffect;
@class VEProject;

/* Numbers for MLT and libavfilter: always with a point, whatever the
 * user's locale says. */
NSString *VENum(double value);

/* Seconds to the nearest frame, never below 0. */
int VEFrameForSeconds(double seconds, double fps);

/* An MLT filter by its name and what is set on it. */
@interface VEFilterSpec : NSObject
@property (nonatomic, readonly, copy) NSString *service;
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *settings;
+ (instancetype)filterWithService:(NSString *)service
                         settings:(NSDictionary<NSString *, NSString *> *)settings;
@end

/* The frame of a film, and how many of its pixels one pixel of the
 * project is: 1 but for an export at another size, since the user set
 * positions and radii while looking at the project's frame. */
typedef struct
{
  double fps;
  int width;
  int height;
  double pixelScale;
} VEFilmFormat;

/* What the settings of a clip mean as MLT filters. This is the one place
 * that knows, for the preview and for the export. Positions count from the
 * clip's first frame. */
@interface VEClipFilters : NSObject

/* Nil with an error for an effect that cannot be applied as it is. */
+ (VEFilterSpec *)filterForEffect:(VEEffect *)effect
                           format:(VEFilmFormat)format
                            error:(NSError **)error;
+ (VEFilterSpec *)filterForAudioEffect:(VEAudioEffect *)effect;

/* The names of the files the clip's effects need that cannot be read. The
 * picture filters leave these effects out. */
+ (NSArray<NSString *> *)unreadableEffectFilesOfClip:(VEClip *)clip;

/* heldFrames is how long the picture stands still at the clip's end,
 * under another one that moves in; 0 for not at all. */
- (instancetype)initWithClip:(VEClip *)clip
                     project:(VEProject *)project
                      format:(VEFilmFormat)format
                lengthFrames:(int)lengthFrames
                  heldFrames:(int)heldFrames;

/* What has to be drawn of a title: all of it, or without the background
 * when the text comes in over it, which the filters then add. */
+ (NSDictionary *)titlePayloadToDraw:(VEClip *)clip;

/* In the order they are applied. */
- (NSArray<VEFilterSpec *> *)pictureFilters:(NSError **)error;
- (NSArray<VEFilterSpec *> *)soundFilters;

@end
