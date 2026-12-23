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

/* Where the arriving picture starts, as a part of the frame, and how far
 * it is turned; it always ends filling the frame straight. The numbers
 * follow what the effects machines of broadcast television did: a squeeze
 * comes in from the side, a zoom grows out of the middle, and a fly in
 * arrives turned from the upper right with a border around it. */
typedef struct
{
  double x, y, width, height;   // parts of the frame, 0..1
  double rotationDegrees;
} VEMoveStart;

/* How far a move has come after a part of its time, both 0..1: it eases in
 * and out. */
double VEEasedProgress(double part);

/* NO when the transition is not a move. */
BOOL VEMoveStartForTransition(NSString *transitionID, VEMoveStart *out);

/* A mosaic as MLT's filter obscure reads it, for the picture of a clip that
 * the filter is given. The filter fits only the place to that picture, not
 * the squares, and it leaves a column of the picture between squares with an
 * odd width, so all are even here. */
typedef struct
{
  double left, top, right, bottom;   // parts of the picture, 0..1
  double block;                      // pixels of the picture
} VEMosaicArea;

void VEMosaicGeometry(char *text, size_t length, VEMosaicArea area,
                      int filmWidth, int filmHeight, int width, int height);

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

/* A picture of noise, by which a random dissolve chooses its pixels. */
@property (nonatomic, copy) NSString *grainMap;

/* The files with the rings of the clip's click highlights, by the place of
 * the effect among the clip's. An effect without one draws nothing. */
@property (nonatomic, copy) NSDictionary<NSNumber *, NSString *> *clickRings;

/* What has to be drawn of a title: all of it, or without the background
 * when the text moves over it. */
+ (NSDictionary *)titlePayloadToDraw:(VEClip *)clip;

/* Several lines that move are credits: they pass through the frame while the
 * clip lasts. A single one comes into its place and stays there. */
+ (BOOL)titlePayloadRolls:(NSDictionary *)payload;

/* The size of the picture that this is drawn on: the frame, or for a text
 * that rolls through it as high as the text is. */
+ (NSSize)sizeOfTitlePayload:(NSDictionary *)payload
                      format:(VEFilmFormat)format;

/* The rectangle of a title's text in the frame while it moves, and nil for
 * one that stands still. It comes up from below: one line into its place,
 * in a clip that is too short for it quicker, since it has to arrive;
 * several lines are credits, which pass through the frame and leave it at
 * the top while the clip lasts. */
- (NSString *)pathOfTitle;

/* In the order they are applied. */
- (NSArray<VEFilterSpec *> *)pictureFilters:(NSError **)error;
- (NSArray<VEFilterSpec *> *)soundFilters;

@end
