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
 * Use it for every helper program. Its input is the NSPipe that was set, or
 * else empty: a file handle set as standard input is not read. */
- (void)launchRegistered;

@end
