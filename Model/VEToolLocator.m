/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEToolLocator.h"

#import <stdlib.h>

@implementation VEToolLocator

+ (NSString *)pathOfExecutable:(NSString *)name
{
  if ([name length] == 0)
    return nil;

  const char *pathEnv = getenv("PATH");
  NSString *searchPath = (pathEnv != NULL && *pathEnv != '\0')
    ? @(pathEnv)
    : @"/usr/local/bin:/usr/bin:/bin";

  NSFileManager *fileManager = [NSFileManager defaultManager];
  for (NSString *directory in [searchPath componentsSeparatedByString: @":"])
    {
      if ([directory length] == 0)
        continue;
      NSString *candidate =
        [directory stringByAppendingPathComponent: name];
      if ([fileManager isExecutableFileAtPath: candidate])
        return candidate;
    }
  return nil;
}

@end
