/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Times are shown as timecode, hours to frames, because an editor is cut
 * frame by frame and "4.04 seconds" says nothing about which frame that
 * is. The same class reads a timecode back, so fields can be typed in. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VETimecode.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  PASS_EQUAL([VETimecode stringFromSeconds: 0.0 fps: 25.0], @"00:00:00:00",
             "the start of a film");
  PASS_EQUAL([VETimecode stringFromSeconds: 4.0 fps: 25.0], @"00:00:04:00",
             "whole seconds");
  PASS_EQUAL([VETimecode stringFromSeconds: 4.0 + 12.0 / 25.0 fps: 25.0],
             @"00:00:04:12", "and the frame inside the second");
  PASS_EQUAL([VETimecode stringFromSeconds: 3661.5 fps: 30.0],
             @"01:01:01:15", "hours, minutes, seconds and frames");
  PASS_EQUAL([VETimecode stringFromSeconds: -3.0 fps: 25.0], @"00:00:00:00",
             "a time before the start is the start");

  /* Rounding never invents a frame that does not exist. */
  PASS_EQUAL([VETimecode stringFromSeconds: 1.9999 fps: 25.0], @"00:00:02:00",
             "the last sliver of a second is the next second");
  PASS_EQUAL([VETimecode stringFromSeconds: 2.0 fps: 0.0], @"00:00:02:00",
             "a project without a frame rate still shows the time");

  PASS([VETimecode secondsFromString: @"00:00:04:12" fps: 25.0]
         == 4.0 + 12.0 / 25.0,
       "a timecode reads back as the time it names");
  PASS([VETimecode secondsFromString: @"01:01:01:15" fps: 30.0]
         == 3661.5, "with hours as well");
  PASS([VETimecode secondsFromString: @"2:30" fps: 25.0] == 150.0,
       "minutes and seconds alone are understood");
  PASS([VETimecode secondsFromString: @"7.5" fps: 25.0] == 7.5,
       "and so is a plain number of seconds");
  PASS([VETimecode secondsFromString: @"nonsense" fps: 25.0] < 0.0,
       "anything else is refused instead of guessed at");

  /* What is shown can be typed back in. */
  double time = 12.0 + 7.0 / 30.0;
  PASS(fabs([VETimecode secondsFromString:
              [VETimecode stringFromSeconds: time fps: 30.0] fps: 30.0]
            - time) < 1e-9,
       "showing and reading a time are the same round trip");

  [arp release];
  return 0;
}
