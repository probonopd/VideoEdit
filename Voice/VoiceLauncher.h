/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Starts FFmpeg from a thread that never ends. */
@interface VoiceLauncher : NSObject
{
@private
  NSTask *_task;
  NSException *_problem;
}
/* Like -launch of the task, from any thread, with its exceptions. */
+ (void)launch:(NSTask *)task;
@end
