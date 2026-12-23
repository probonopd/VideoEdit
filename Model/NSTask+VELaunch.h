/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@interface NSTask (VELaunch)

/* Like -launch, but the program begins only when the task is entered into
 * the list of running ones. With -launch a program that ends at once can be
 * collected by the run loop of another thread before that; the task then
 * seems to run forever and -waitUntilExit never returns.
 *
 * The program is started by a thread of its own that never ends, whichever
 * thread asks for it. NSTaskDidTerminateNotification arrives there.
 *
 * Use it for every helper program. Its input is the NSPipe that was set, or
 * else empty: a file handle set as standard input is not read. */
- (void)launchRegistered;

/* Returns when the program has ended, within a few milliseconds of it.
 * -waitUntilExit looks only ten times a second, which for a helper that
 * runs for a twentieth of a second doubles the time. For worker threads:
 * the run loop does not run meanwhile. */
- (void)waitForExit;

/* How many programs this process has started that way. Starting one costs
 * more than most of them then do, so tests count them. */
+ (NSUInteger)registeredLaunchCount;

@end
