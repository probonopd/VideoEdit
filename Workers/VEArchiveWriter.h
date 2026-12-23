/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEProject;

extern NSString * const VEArchiveErrorDomain;

typedef NS_ENUM(NSInteger, VEArchiveError)
{
  VEArchiveErrorMissingMedia = 1,
  VEArchiveErrorCancelled = 2,
  VEArchiveErrorDiskFull = 3,
  VEArchiveErrorFailed = 4
};

/* Packs a project and every file it uses into one zip file. Inside, the
 * project names its media relative to itself, so the unpacked folder opens
 * on any machine. Media that cannot be found is an error: an archive with
 * holes would be noticed only when the originals are gone. An archive that
 * is already there is replaced only by a complete one. */
@interface VEArchiveWriter : NSObject

@property (nonatomic, retain, readonly) NSURL *archiveURL;

/* Called once on the main thread, with nil or the reason nothing was
 * written. */
@property (nonatomic, copy) void (^completionHandler)(NSURL *archiveURL,
                                                      NSError *error);

/* Takes the project as it is now; the result is owned (+1). */
+ (instancetype)writerWithProject:(VEProject *)project
                      projectURL:(NSURL *)projectURL
                      archiveURL:(NSURL *)archiveURL;

/* What there is to pack, and how much of it is packed (0 to 1). */
@property (nonatomic, readonly) unsigned long long totalBytes;
@property (nonatomic, readonly) double progress;

- (BOOL)start;
- (void)cancel;
/* Returns when nothing of the work is left but, unless it was cancelled,
 * the archive; for an application that is about to end. */
- (void)waitUntilFinished;

@end
