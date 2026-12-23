/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VideoDocument;

/* Files into the media library of a film, for an assistant: a job that ends
 * in one undoable step. Main thread only. */
@interface VEAgentImport : NSObject

/* Starts it and returns the id of the job, or nil with an error when one of
 * the paths is not that of a film, a photo or a sound. */
+ (NSString *)startWithPaths:(NSArray<NSString *> *)paths
                        film:(VideoDocument *)film
                       error:(NSError **)error;

@end
