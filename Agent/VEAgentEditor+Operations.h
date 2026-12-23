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
@interface VEAgentEditor (Names)
+ (VEAgentOperation *)operationNamed:(id)name error:(NSError **)error;
@end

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

/* Where clips lie over each other, by track, and a sentence for each track
 * on which more of it does so than before. */
+ (NSDictionary<NSString *, NSArray *> *)overlapsIn:(VETimeline *)timeline;
+ (NSArray<NSString *> *)textsOfOverlapsIn:(VETimeline *)timeline
                                     since:(NSDictionary *)before;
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

@interface VEAgentEditor (Picture)
+ (NSArray<VEAgentOperation *> *)pictureOperations;
/* Titles are placed with a look of their own. */
+ (BOOL)checkPlaceable:(NSArray<VEClip *> *)clips step:(VEAgentStep *)step
                 error:(NSError **)error;
/* Whether a property with keyframes can have the value. */
+ (BOOL)checkValue:(double)value ofKeyedProperty:(NSString *)property
            ofClip:(VEClip *)clip step:(VEAgentStep *)step
             error:(NSError **)error;
@end

@interface VEAgentEditor (Effects)
+ (NSArray<VEAgentOperation *> *)effectOperations;
@end

@interface VEAgentEditor (Project)
+ (NSArray<VEAgentOperation *> *)projectOperations;
@end
