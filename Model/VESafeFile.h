/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString * const VESafeFileErrorDomain;

typedef NS_ENUM(NSInteger, VESafeFileError)
{
  VESafeFileErrorDiskFull = 1,
  VESafeFileErrorNotAllowed = 2,
  VESafeFileErrorWriteFailed = 3
};

/* Replaces a file only by a complete new one. The data goes into a new file
 * beside the old one and onto the disk itself before it takes the old one's
 * name; whatever fails on the way, the old file stays as it is and nothing
 * else is left behind. */
@interface VESafeFile : NSObject

/* On failure *error always says in the user's words what went wrong. */
+ (BOOL)writeData:(NSData *)data
           toPath:(NSString *)path
            error:(NSError **)error;

@end
