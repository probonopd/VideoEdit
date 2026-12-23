/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* A project from a folder about which the user has to be asked first, for an
 * assistant: a job that ends with the film. Nothing of the project is read
 * before the answer. Main thread only. */
@interface VEAgentOpening : NSObject

/* Asks and returns the id of the job, or nil with an error when no window is
 * open in which the user could be asked. */
+ (NSString *)startWithPath:(NSString *)path error:(NSError **)error;

+ (NSError *)refusalOfFile:(NSString *)path;

@end
