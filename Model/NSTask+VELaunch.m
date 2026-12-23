/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NSTask+VELaunch.h"

static NSUInteger launchCount = 0;

@implementation NSTask (VELaunch)

+ (NSUInteger)registeredLaunchCount
{
  return __sync_fetch_and_add(&launchCount, 0);
}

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
  __sync_fetch_and_add(&launchCount, 1);
  [[input fileHandleForWriting] writeData:
    [@"\n" dataUsingEncoding: NSASCIIStringEncoding]];
  if (input != given)
    [[input fileHandleForWriting] closeFile];
}

- (void)waitForExit
{
  while ([self isRunning])
    usleep(2000);
  /* The toolkit announces the end through the thread's run loop and holds
   * the task, with its pipes, until that has run once. */
  [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                           beforeDate: [NSDate date]];
}

@end
