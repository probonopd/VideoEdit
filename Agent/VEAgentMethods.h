/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The table of everything an assistant can ask for: what the connection
 * itself answers, and the methods and operations of VEAgentReader and
 * VEAgentEditor. The tools of videoedit-mcp and the list of videoeditctl are
 * made from it, so that each method is described in one place. */
@interface VEAgentMethods : NSObject

/* One dictionary for each method: "name", "description", "inputSchema", and
 * where it applies "tool", "title", "pictures" (see VEAgentReader.h),
 * "changes" (it does something, and may carry a requestId) and "reader" (it
 * is one of VEAgentReader). */
+ (NSArray<NSDictionary *> *)methods;
+ (NSDictionary *)methodNamed:(NSString *)name;

/* A sentence when these params do not fit the inputSchema of the method:
 * something missing, unknown or of the wrong kind. */
+ (NSString *)problemWithParams:(NSDictionary *)params
                       ofMethod:(NSDictionary *)method;

/* The tools as an MCP client gets them, each with its "method", and the
 * instructions for the assistant. */
+ (NSDictionary *)toolTable;

@end
