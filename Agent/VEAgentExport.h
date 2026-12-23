/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VideoDocument;

/* The film into a new file, for an assistant: the same export as that of the
 * export panel, as a job. Main thread only. */
@interface VEAgentExport : NSObject

/* The names of the purposes, see VEExportSettings. */
+ (NSArray<NSString *> *)purposes;

/* Starts it with "path", "purpose" and "time" and returns the id of the job,
 * or nil with an error when it cannot be started. */
+ (NSString *)startWithParams:(NSDictionary *)params
                         film:(VideoDocument *)film
                        error:(NSError **)error;

@end
