/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A tooltip explains what the pointer rests on. When that scrolls away the
 * tooltip goes, too. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VEApplication.h"

static void waitFor(NSTimeInterval seconds)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while ([end timeIntervalSinceNow] > 0.0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                             beforeDate: end];
}

static void sendMouse(NSEventType type, NSWindow *window, NSPoint where)
{
  [NSApp sendEvent: [NSEvent mouseEventWithType: type location: where
    modifierFlags: 0 timestamp: 0 windowNumber: [window windowNumber]
          context: [window graphicsContext] eventNumber: 0 clickCount: 0
         pressure: 0.0]];
}

static NSUInteger floating(void)
{
  NSUInteger count = 0;
  for (NSWindow *window in [NSApp windows])
    if ([window isVisible] && [window level] == NSPopUpMenuWindowLevel)
      count++;
  return count;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [VEApplication sharedApplication];
  PASS([NSApp isKindOfClass: [VEApplication class]],
       "the application is the one that looks after tooltips");
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(100, 100, 300, 200)
              styleMask: NSTitledWindowMask
                backing: NSBackingStoreBuffered defer: NO];
  [window setReleasedWhenClosed: NO];
  NSButton *button =
    [[[NSButton alloc] initWithFrame: NSMakeRect(20, 20, 100, 30)] autorelease];
  [button setToolTip: @"What the button does"];
  [[window contentView] addSubview: button];
  [window orderFront: nil];
  waitFor(0.2);

  NSPoint away = NSMakePoint(200, 150), there = NSMakePoint(60, 35);
  for (int round = 0; round < 2; round++)
    {
      sendMouse(NSMouseMoved, window, away);
      sendMouse(NSMouseMoved, window, there);
      waitFor(0.9);
      PASS(floating() == 1, "a tooltip comes up (%lu)",
           (unsigned long)floating());
      sendMouse(NSScrollWheel, window, there);
      PASS(floating() == 0, "and goes when the wheel turns (%lu)",
           (unsigned long)floating());
    }
  sendMouse(NSMouseMoved, window, away);
  sendMouse(NSMouseMoved, window, there);
  sendMouse(NSScrollWheel, window, there);
  waitFor(0.9);
  PASS(floating() == 0, "one that was about to come up stays away");

  sendMouse(NSMouseMoved, window, away);
  sendMouse(NSMouseMoved, window, there);
  waitFor(0.9);
  for (NSWindow *tip in [NSApp windows])
    if ([tip isVisible] && [tip level] == NSPopUpMenuWindowLevel)
      sendMouse(NSMouseMoved, tip, NSMakePoint(5, 5));
  PASS(floating() == 0, "a tooltip gives way to the pointer (%lu)",
       (unsigned long)floating());

  [window close];
  [window release];
  [arp release];
  return 0;
}
