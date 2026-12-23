/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VideoDocument;

/* Everything an assistant can ask about a film. Main thread only. */
@interface VEAgentReader : NSObject

/* One dictionary for each method: "name", "description", "inputSchema" (JSON
 * Schema of its params, without "document", which the caller adds), and
 * where it applies
 *   "tool"      the name of the MCP tool that is made from it; without one
 *               the method is reached with videoeditctl only
 *   "pictures"  @YES when it hands out pictures: it is then refused while
 *               "Allow Pictures of the Film" is off */
+ (NSArray<NSDictionary *> *)methods;

/* The answer as JSON objects; "document" and "revision" are added by the
 * caller. A picture anywhere in it is { "path", "mimeType" }. A longer
 * piece of work answers with -[VEAgentJobs answerForJob:]. */
+ (id)callMethod:(NSString *)method
          params:(NSDictionary *)params
        document:(VideoDocument *)document
           error:(NSError **)error;

@end
