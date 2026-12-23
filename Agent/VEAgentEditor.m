/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor.h"
#import "VEAgentSupport.h"

/* A place holder until the part "Changing" is merged. */
@implementation VEAgentEditor

+ (NSArray<NSDictionary *> *)operations
{
  return @[];
}

+ (id)refusalWithError:(NSError **)error
{
  if (error != NULL)
    *error = VEAgentError (VEAgentErrorRefused,
                           @"The film cannot be changed yet.");
  return nil;
}

+ (id)dryRun:(NSArray *)ops
    document:(VideoDocument *)document
       error:(NSError **)error
{
  (void)ops;
  (void)document;
  return [self refusalWithError: error];
}

+ (id)apply:(NSArray *)ops
      label:(NSString *)label
   document:(VideoDocument *)document
    command:(VECommand **)command
      error:(NSError **)error
{
  (void)ops;
  (void)label;
  (void)document;
  (void)command;
  return [self refusalWithError: error];
}

@end
