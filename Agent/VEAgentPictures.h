/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEBackgroundTask;

/* Pictures of the finished film as files, for somebody who reads files. An
 * engine of its own makes them on the thread that asks, one request after
 * the other, so that neither the playhead nor playback notices.
 *
 * The files lie in a directory that only the user can read; it is removed
 * when the application ends. */
@interface VEAgentPictures : NSObject

/* The film is given as -[VEProject plistRepresentation]. The area is in
 * parts of the frame from its top left. Nil without an error when the task
 * was cancelled. Calls "progress" with a number from 0 to 1. */
+ (NSDictionary *)pictureOfFilm:(NSDictionary *)plist
                         atTime:(double)time
                           area:(NSRect)area
                          width:(int)width
                           task:(VEBackgroundTask *)task
                          error:(NSError **)error;

/* Small pictures of these times on one sheet, numbered from 1, with the
 * time under each. */
+ (NSDictionary *)sheetOfFilm:(NSDictionary *)plist
                      atTimes:(NSArray<NSNumber *> *)times
                        width:(int)width
                         task:(VEBackgroundTask *)task
                     progress:(void (^)(double done))progress
                        error:(NSError **)error;

/* Makes the directory when there is none yet. */
+ (NSString *)directory;
+ (void)removeDirectory;

@end
