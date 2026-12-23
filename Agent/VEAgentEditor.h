/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VideoDocument;
@class VECommand;

/* Everything an assistant can do to a film. Main thread only. */
@interface VEAgentEditor : NSObject

/* One dictionary for each operation: "op", "description", "parameters"
 * (a dictionary of JSON Schemas by name). */
+ (NSArray<NSDictionary *> *)operations;

/* What the operations would change. Touches nothing. */
+ (id)dryRun:(NSArray *)ops
    document:(VideoDocument *)document
       error:(NSError **)error;

/* Puts one command on the document's stack, or none and an error (see
 * VEAgentOperationError), and shows the change with -[TimelineController
 * refreshAfterModelChange:]. The caller has compared the revision, adds the
 * new one to the answer, and shows the notice. "command" is not retained for
 * the caller. */
+ (id)apply:(NSArray *)ops
      label:(NSString *)label
   document:(VideoDocument *)document
    command:(VECommand **)command
      error:(NSError **)error;

@end

@interface VEAgentEditor (Brief)

/* The operations for the schema of a request, which an assistant pays for in every
 * conversation: some words on the operations of everyday editing, and the
 * names of the others with a sentence on each, as JSON Schemas. */
+ (NSArray<NSDictionary *> *)briefOperations;

/* These entries of +operations, or nil and an error that names all. */
+ (NSArray<NSDictionary *> *)operationsNamed:(NSArray *)names
                                       error:(NSError **)error;

@end
