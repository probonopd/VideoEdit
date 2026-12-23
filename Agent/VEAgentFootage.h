/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEBackgroundTask;
@class VEClip;
@class VEInputEvents;
@class VEProject;

/* Pairs of seconds of the film, in order and apart from each other. */
NSArray<NSArray<NSNumber *> *> *VEAgentUnion (
  NSArray<NSArray<NSNumber *> *> *ranges, double gap);
NSArray<NSArray<NSNumber *> *> *VEAgentIntersection (
  NSArray<NSArray<NSNumber *> *> *a, NSArray<NSArray<NSNumber *> *> *b);
/* What is left of [from, to] without the ranges. */
NSArray<NSArray<NSNumber *> *> *VEAgentComplement (
  NSArray<NSArray<NSNumber *> *> *ranges, double from, double to);

/* A clip as it was when somebody asked about the film, for a thread that
 * must not touch the document. What is found in its media becomes a time and
 * a place of the film here: through the in point, the speed and the
 * direction, and through the size and the place of the picture. */
@interface VEAgentFootage : NSObject

@property (nonatomic, readonly) VEClip *clip;
/* video, sound, picture or title, and words of the film. */
@property (nonatomic, readonly) NSString *kind;
@property (nonatomic, readonly) NSDictionary *words;
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) NSString *trackName;
@property (nonatomic, readonly) BOOL isOnStoryline;
/* Whether its picture is in the film, and whether its sound is. */
@property (nonatomic, readonly) BOOL isSeen;
@property (nonatomic, readonly) BOOL isHeard;
@property (nonatomic, readonly) double mediaLength;
/* The part of the clip that was asked about. */
@property (nonatomic, readonly) double from;
@property (nonatomic, readonly) double to;

/* Main thread. The clips of a range, or one clip in it, by their start. */
+ (NSArray<VEAgentFootage *> *)footageOfProject:(VEProject *)project
                                           from:(double)from to:(double)to
                                           clip:(VEClip *)only;

/* Whether there is a picture that a scan can read. */
- (BOOL)hasMovingPicture;

/* The entries of a list of a scan that lie in this clip, with "from" and
 * "to", or "time", in seconds of the film, and "area" as parts of the frame,
 * [x, y, width, height]; an area that cannot be told is left out. */
- (NSArray<NSDictionary *> *)filmEntries:(NSArray<NSDictionary *> *)entries;
/* The same for pairs of seconds. */
- (NSArray<NSArray<NSNumber *> *> *)filmRanges:
    (NSArray<NSArray<NSNumber *> *> *)ranges;
/* Nil when the clip does not show this moment, or not where asked. */
- (NSNumber *)filmTime:(double)mediaTime;
/* An area of the picture of the media as an area of the frame; nil when it
 * is not in sight or cannot be told. */
- (NSArray<NSNumber *> *)frameArea:(NSArray<NSNumber *> *)area
                            atTime:(double)filmTime;

/* What was clicked and pressed during the recording; nil for others. */
- (VEInputEvents *)events;

@end
