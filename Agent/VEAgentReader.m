/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentReader.h"
#import "VEAgentSupport.h"

/* A place holder until the part "Reading" is merged. */
@implementation VEAgentReader

+ (NSArray<NSDictionary *> *)methods
{
  return @[];
}

+ (id)callMethod:(NSString *)method
          params:(NSDictionary *)params
        document:(VideoDocument *)document
           error:(NSError **)error
{
  (void)params;
  (void)document;
  if (error != NULL)
    *error = VEAgentError (VEAgentErrorUnknownMethod,
                           @"There is no method %@.", method);
  return nil;
}

@end
