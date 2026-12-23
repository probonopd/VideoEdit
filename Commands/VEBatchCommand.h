/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECommandStack.h"

extern NSString * const VEBatchErrorDomain;

/* Makes one step, seeing the film as the steps before it have left it. Nil
 * with an error when the step cannot be done. */
typedef VECommand *(^VECommandBuilder)(NSError **error);

/* Several steps as one on the stack, where each is made only when those
 * before it are done, so that it can work with what they made. All or
 * nothing: when a step cannot be done, those before it are taken back in
 * reverse. Undo and redo use the commands that were made the first time. */
@interface VEBatchCommand : VECommand

- (instancetype)initWithName:(NSString *)name
                    builders:(NSArray<VECommandBuilder> *)builders;

/* Called after each step when it is done for the first time. NO with an
 * error takes everything back. */
@property (nonatomic, copy) BOOL (^didExecute)(NSUInteger index,
                                               VECommand *command,
                                               NSError **error);

/* Why -execute answered NO, and at which step; NSNotFound without one. */
@property (nonatomic, readonly) NSError *error;
@property (nonatomic, readonly) NSUInteger failedIndex;

/* What is done. */
@property (nonatomic, readonly, copy) NSArray<VECommand *> *commands;

@end
