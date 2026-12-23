/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor.h"
#import "VEAgentOperation.h"

@class VEBatchCommand;

/* The most operations that one request can have. */
extern const NSUInteger VEMostOperations;

/* The work of the editor on a project, without a document. */
@interface VEAgentEditor (Requests)

/* A command for all of the operations that is not carried out yet. While it
 * is, the changes are written down, one answer for each operation. */
+ (VEBatchCommand *)commandForOperations:(NSArray *)ops
                                   label:(NSString *)label
                                 project:(VEProject *)project
                                 changes:(NSMutableArray *)changes
                                     run:(VEAgentRun *)run
                                   error:(NSError **)error;

/* Carries it out with the block and answers for it. */
+ (NSDictionary *)answerForOperations:(NSArray *)ops
                                label:(NSString *)label
                              project:(VEProject *)project
                              command:(VECommand **)command
                              execute:(BOOL (^)(VECommand *command))execute
                                error:(NSError **)error;

+ (NSDictionary *)dryRun:(NSArray *)ops
                 project:(VEProject *)project
                   error:(NSError **)error;

@end

/* The operations by subject. */
@interface VEAgentEditor (Clips)
+ (NSArray<VEAgentOperation *> *)clipOperations;
@end

@interface VEAgentEditor (Speed)
+ (NSArray<VEAgentOperation *> *)speedOperations;
@end

@interface VEAgentEditor (Sound)
+ (NSArray<VEAgentOperation *> *)soundOperations;
@end

@interface VEAgentEditor (Titles)
+ (NSArray<VEAgentOperation *> *)titleOperations;
@end

@interface VEAgentEditor (Transitions)
+ (NSArray<VEAgentOperation *> *)transitionOperations;
@end

@interface VEAgentEditor (Recordings)
+ (NSArray<VEAgentOperation *> *)recordingOperations;
@end
