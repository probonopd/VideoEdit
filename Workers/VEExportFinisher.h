/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString * const VEExportFinisherErrorDomain;

typedef NS_ENUM(NSInteger, VEExportFinisherError)
{
  /* The rendered file is missing, empty, unreadable or too short. */
  VEExportFinisherErrorIncomplete = 1,
  /* The film could not take its final name. */
  VEExportFinisherErrorCannotMove = 2,
  /* The film is there, but without its chapters. */
  VEExportFinisherErrorChapters = 3,
  /* The disk ran out of room. */
  VEExportFinisherErrorDiskFull = 4
};

/* A film is rendered under a working name beside its final one and only
 * takes the final name once it is known to be whole. A canceled or failed
 * export so leaves nothing that looks like a film, and a film that was
 * there before is still there. Synchronous; call it off the main thread. */
@interface VEExportFinisher : NSObject

/* A new hidden name in the folder of the given path. */
+ (NSString *)workingPathForPath:(NSString *)path;

/* Checks the working file (readable, at least expectedSeconds long), adds
 * the chapters (dictionaries with "time" in seconds and "label") as a
 * stream copy in the given container and gives it its final name. On
 * failure the working file is gone and the final path untouched. Missing
 * chapters are no failure: the film is kept, YES is returned and *warning
 * says so. */
+ (BOOL)finishWorkingFile:(NSString *)workingPath
                     path:(NSString *)path
          expectedSeconds:(double)expectedSeconds
                 chapters:(NSArray<NSDictionary *> *)chapters
                container:(NSString *)container
                  warning:(NSError **)warning
                    error:(NSError **)error;

/* The same, but when replaces is NO and something has the final name by
 * then, it is left alone and the export fails. */
+ (BOOL)finishWorkingFile:(NSString *)workingPath
                     path:(NSString *)path
                 replaces:(BOOL)replaces
          expectedSeconds:(double)expectedSeconds
                 chapters:(NSArray<NSDictionary *> *)chapters
                container:(NSString *)container
                  warning:(NSError **)warning
                    error:(NSError **)error;

/* The last step alone, for a file that needs no looking at. */
+ (BOOL)moveWorkingFile:(NSString *)workingPath
                 toPath:(NSString *)path
               replaces:(BOOL)replaces
                  error:(NSError **)error;

/* What ffmpeg reads chapters from. */
+ (NSString *)chapterMetadataForMarkers:(NSArray<NSDictionary *> *)markers
                               duration:(double)seconds;

/* Bytes free where the path's folder is, or -1 when unknown. */
+ (long long)freeBytesForPath:(NSString *)path;

/* The disk-full error when there is no room left at path, else nil. */
+ (NSError *)diskFullErrorForPath:(NSString *)path;

@end
