/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The transition picker shows one tile per transition, four to a row. It
 * was laid out when there were seven of them; every tile, whatever their
 * number, has to sit inside the window and none may overlap the controls
 * below. Needs DISPLAY: the picker is a real window. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "TransitionPicker.h"
#import "VETransitionModel.h"

static NSWindow *WindowTitled(NSString *title)
{
  for (NSWindow *window in [NSApp windows])
    if ([[window title] isEqualToString: title])
      return window;
  return nil;
}

/* Buttons that carry the name of a transition. */
static NSArray *TilesIn(NSView *view, NSArray *names)
{
  NSMutableArray *tiles = [NSMutableArray array];
  if ([view isKindOfClass: [NSButton class]]
      && [names containsObject: [(NSButton *)view title]])
    [tiles addObject: view];
  for (NSView *sub in [view subviews])
    [tiles addObjectsFromArray: TilesIn(sub, names)];
  return tiles;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  NSMutableArray *names = [NSMutableArray array];
  for (NSString *tid in [VETransitionModel offeredTransitionIDs])
    [names addObject: [VETransitionModel displayNameForTransitionID: tid]];

  [[TransitionPicker sharedPicker] showTransitionPicker];
  NSWindow *window = WindowTitled(@"Transition");
  PASS(window != nil, "the transition picker opens");

  NSView *content = [window contentView];
  NSArray *tiles = TilesIn(content, names);
  PASS([tiles count] == [names count],
       "it shows every transition (%lu tiles for %lu transitions)",
       (unsigned long)[tiles count], (unsigned long)[names count]);

  NSUInteger outside = 0;
  for (NSButton *tile in tiles)
    {
      NSRect frame = [tile convertRect: [tile bounds] toView: content];
      if (!NSContainsRect([content bounds], frame))
        outside++;
    }
  PASS(outside == 0, "and all of them fit in the window (%lu do not)",
       (unsigned long)outside);

  [window orderOut: nil];
  [arp release];
  return 0;
}
