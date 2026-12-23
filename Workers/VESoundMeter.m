/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESoundMeter.h"
#import "VECaptureProcess.h"
#import "VESoundInput.h"

#include <math.h>

@implementation VESoundMeter
{
  VECaptureProcess *_process;
}

@synthesize input = _input;

- (void)dealloc
{
  [self setInput: nil];
  [super dealloc];
}

- (void)setInput:(VESoundInput *)input
{
  if (input == _input)
    return;
  if (_process != nil)
    {
      /* At once: a microphone may allow only one listener, and the next
       * one comes right after this. */
      [_process killNow];
      [_process release];
      _process = nil;
    }
  [_input release];
  _input = [input retain];
  if (_input == nil)
    return;
  _process = [VECaptureProcess new];
  NSArray *arguments =
    [[@[ @"-hide_banner", @"-loglevel", @"quiet", @"-nostats",
         @"-stats_period", @"0.05" ]
       arrayByAddingObjectsFromArray: [_input inputArguments]]
       arrayByAddingObjectsFromArray:
         @[ @"-af", [VECaptureProcess levelFilter], @"-f", @"null", @"-" ]];
  [_process launch: arguments log: nil];
}

- (double)level
{
  return _process == nil || [_process hasEnded] ? -INFINITY
                                                : [_process level];
}

- (BOOL)hasFailed
{
  return _process != nil && [_process hasEnded];
}

@end
