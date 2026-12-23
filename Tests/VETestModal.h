/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Lets a modal session that a test has just stopped from a timer come to
 * its end. The session looks whether it was stopped only after an event,
 * and for an event only when its wait returns. In the released GNUstep the
 * wait that follows a timer has no end when no other timer is left, so an
 * event that the timer itself posted lies there unseen: a second timer ends
 * that wait. */
static inline void VETestWakeModalLoop(void)
{
  [NSApp postEvent: [NSEvent otherEventWithType: NSApplicationDefined
                                       location: NSZeroPoint
                                  modifierFlags: 0
                                      timestamp: 0
                                   windowNumber: 0
                                        context: nil
                                        subtype: 0
                                          data1: 0
                                          data2: 0]
           atStart: NO];
  [[NSRunLoop currentRunLoop] addTimer:
    [NSTimer timerWithTimeInterval: 0.05 target: [NSNull null]
                          selector: @selector(self) userInfo: nil
                           repeats: NO]
    forMode: NSModalPanelRunLoopMode];
}
