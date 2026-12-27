/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Escape in Full Screen ended the application: the window went away while
 * it was still handling the key.
 * Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "Testing.h"
#import "ViewerController.h"

@interface ViewerController (FullScreenAccess)
- (void)toggleFullscreen:(id)sender;
@end

static BOOL sHandlingKey = NO;
static BOOL sGoneTooEarly = NO;

/* Goes away together with the window it is attached to. */
@interface WindowWitness : NSObject
@end

@implementation WindowWitness
- (void)dealloc
{
  if (sHandlingKey)
    sGoneTooEarly = YES;
  [super dealloc];
}
@end

static void PressEscape(NSInteger number)
{
  NSEvent *event = [NSEvent keyEventWithType: NSKeyDown
                                    location: NSZeroPoint
                               modifierFlags: 0
                                   timestamp: 0
                                windowNumber: number
                                     context: nil
                                  characters: @"\e"
                 charactersIgnoringModifiers: @"\e"
                                   isARepeat: NO
                                     keyCode: 9];
  sHandlingKey = YES;
  [NSApp sendEvent: event];
  sHandlingKey = NO;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  ViewerController *viewer = [[ViewerController alloc] init];
  NSView *view = [viewer view];
  [view setFrameSize: NSMakeSize(900, 400)];
  NSView *picture = [viewer valueForKey: @"frameView"];
  NSView *stage = [viewer valueForKey: @"stageView"];
  NSView *seek = [viewer valueForKey: @"seekBar"];
  NSView *transport = [viewer valueForKey: @"transportBar"];
  NSRect seekFrame = [seek frame];

  for (int i = 0; i < 3; i++)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      [viewer toggleFullscreen: nil];
      NSWindow *window = [viewer valueForKey: @"fullscreenWindow"];
      NSInteger number = [window windowNumber];
      PASS(window != nil && [picture window] == window,
           "Full Screen shows the picture in a window of its own");
      PASS([window level] > NSMainMenuWindowLevel, "above the menu bar");
      PASS([seek window] == window && [transport window] == window
           && ![seek isHiddenOrHasHiddenAncestor],
           "with the controls over the picture");
      static char key;
      WindowWitness *witness = [WindowWitness new];
      objc_setAssociatedObject(window, &key, witness,
                               OBJC_ASSOCIATION_RETAIN);
      [witness release];
      /* Looking the window up keeps it alive until the pool is gone, which
       * would hide the fault. */
      [pool release];
      pool = [NSAutoreleasePool new];
      PressEscape(number);
      PASS(!sGoneTooEarly, "the window outlives the key it handles");
      PASS([viewer valueForKey: @"fullscreenWindow"] == nil
           && [picture superview] == stage,
           "Escape puts it back into the viewer");
      PASS([seek superview] == view && [transport superview] == view
           && NSEqualRects([seek frame], seekFrame)
           && NSWidth([transport frame]) == NSWidth([view bounds]),
           "and the controls to their places");
      [pool release];
      [[NSRunLoop currentRunLoop] runUntilDate:
        [NSDate dateWithTimeIntervalSinceNow: 0.1]];
      PASS([NSApp windowWithWindowNumber: number] == nil,
           "and the window is gone");
    }

  [viewer shutdown];
  [viewer release];
  [arp release];
  return 0;
}
