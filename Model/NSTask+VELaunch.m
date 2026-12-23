/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NSTask+VELaunch.h"

static NSUInteger launchCount = 0;

/* Numbers are written with a point in every file and argument these programs
 * get. melt goes by the user's language when it sets up some of its filters,
 * and where 1.5 is written 1,5 it lost tracks of the sound. Letters
 * stay as they are, for the names of files. */
static NSString * const kScript =
  @"[ -z \"$LC_ALL\" ] || { LC_CTYPE=$LC_ALL; export LC_CTYPE; }; "
  @"unset LC_ALL; LC_NUMERIC=C; export LC_NUMERIC; "
  @"IFS= read -r go && exec \"$0\" \"$@\"";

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
    [@[ @"-c", kScript, program ]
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
