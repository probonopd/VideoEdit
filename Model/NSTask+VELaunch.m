/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NSTask+VELaunch.h"

@implementation NSTask (VELaunch)

- (void)launchRegistered
{
  NSString *program = [self launchPath];
  if (![[NSFileManager defaultManager] isExecutableFileAtPath: program])
    [NSException raise: NSInvalidArgumentException
                format: @"There is no program %@", program];

  /* The shell waits for a line on its input and then becomes the program,
   * in the same process. The line is written after -launch has entered the
   * process into the list. */
  id given = [self standardInput];
  NSPipe *input = [given isKindOfClass: [NSPipe class]] ? given
    : [NSPipe pipe];
  [self setStandardInput: input];
  [self setLaunchPath: @"/bin/sh"];
  [self setArguments:
    [@[ @"-c", @"IFS= read -r go && exec \"$0\" \"$@\"", program ]
      arrayByAddingObjectsFromArray: [self arguments] ?: @[]]];
  [self launch];
  [[input fileHandleForWriting] writeData:
    [@"\n" dataUsingEncoding: NSASCIIStringEncoding]];
  if (input != given)
    [[input fileHandleForWriting] closeFile];
}

@end
