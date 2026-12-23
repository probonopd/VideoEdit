/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEBackgroundTask;

/* A picture as it lies in the file, still packed. */
typedef struct
{
  /* From the beginning of the file. */
  double time;
  int size;
  BOOL key;
  /* All pictures up to this one can be unpacked without a later one. */
  BOOL closed;
} VEScanPacket;

/* A small picture in planes: brightness, and colors at half the size. */
typedef struct
{
  double time;
  int width, height;
  const unsigned char *y, *cb, *cr;
} VEScanPicture;

/* An error whose sentence names the file. */
extern NSError *VEScanError(NSString *path, NSString *format);

/* Runs a program with low priority and hands on what it writes, ending it
 * when the task is cancelled. The error output of the program goes to the
 * second block line by line when there is one. The feeder, when given, is a
 * program whose output becomes the input of the first. YES when the program
 * ended well. */
extern BOOL VEScanRun(NSArray<NSString *> *command,
                      NSArray<NSString *> *feeder, VEBackgroundTask *task,
                      void (^output)(const char *bytes, size_t length),
                      void (^line)(const char *line));

/* Reads what a film file holds: first only the sizes of its pictures, then
 * those pictures that are asked for, in small. */
@interface VEPictureScanReader : NSObject

/* As the picture is shown. */
@property (nonatomic, readonly) int width;
@property (nonatomic, readonly) int height;
@property (nonatomic, readonly) double framesPerSecond;
/* Sorted by time. They begin with the keyframe at or before the start. */
@property (nonatomic, readonly) const VEScanPacket *packets;
@property (nonatomic, readonly) NSUInteger count;

/* Nil with an error when there is no picture to be read; nil without one
 * when the task was cancelled. */
- (instancetype)initWithPath:(NSString *)path from:(double)from to:(double)to
                        task:(VEBackgroundTask *)task error:(NSError **)error;

/* Unpacks parts of the film. Each range begins with a keyframe and ends with
 * a closed packet; they are sorted and do not overlap. All pictures of them
 * are unpacked, those that the FFmpeg expression selects are handed on. NO
 * when it was cancelled or, with an error, when nothing came. */
- (BOOL)readRanges:(const NSRange *)ranges count:(NSUInteger)count
         selection:(NSString *)selection
           picture:(void (^)(const VEScanPicture *picture))block
             error:(NSError **)error;

@end
