/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEClip;
@class VEProject;

/* How often each value of red, green and blue is in a picture, and the
 * grade (the numbers of the effect "grade") that makes one picture look
 * like another or a part of it neutral. */
@interface VEColorSample : NSObject

/* Counts the pixels of an area, in parts of the picture from its top
 * left. */
- (void)addPicture:(NSBitmapImageRep *)picture area:(NSRect)area;

/* The value from 0 to 1 that a part (0 to 1) of the pixels stays below;
 * channel 0 is red, 1 green, 2 blue. */
- (double)valueBelowWhichIs:(double)part inChannel:(int)channel;
- (double)meanOfChannel:(int)channel;

/* What a clip looks like by itself, whole and opaque, at some moments of
 * it in seconds from its start, and the pixels of an area of its picture.
 * With its effects, but without a grade when that is to be made anew. Nil
 * when it cannot be shown, such as when its media is missing. */
+ (VEColorSample *)sampleOfClip:(VEClip *)clip
                      inProject:(VEProject *)project
                          times:(NSArray<NSNumber *> *)times
                           area:(NSRect)area
                   withoutGrade:(BOOL)withoutGrade;
/* The whole picture at three moments spread over the clip. */
+ (VEColorSample *)sampleOfClip:(VEClip *)clip
                      inProject:(VEProject *)project
                   withoutGrade:(BOOL)withoutGrade;

/* The grade that gives the receiver's picture the shadows, midtones and
 * highlights of the other in each channel. */
- (NSDictionary<NSString *, NSNumber *> *)gradeToMatch:(VEColorSample *)other;

/* The gains that make the mean color of the receiver gray and as bright as
 * it is, on top of the given numbers of a grade. Nil when it is too dark or
 * clipped, where nothing can be known about its color. */
- (NSDictionary<NSString *, NSNumber *> *)gainsToNeutralFromGrade:
                                  (NSDictionary<NSString *, NSNumber *> *)grade;

@end
