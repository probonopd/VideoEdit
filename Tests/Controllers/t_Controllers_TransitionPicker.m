/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The transition picker shows one tile per transition, four to a row. It
 * was laid out when there were seven of them; every tile, whatever their
 * number, has to sit inside the window and none may overlap the controls
 * below. A move also brings a border, whose width and colour are set
 * here and belong to the transition that is being made. Needs DISPLAY:
 * the picker is a real window. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "TransitionPicker.h"
#import "VETransitionModel.h"
#import "VEHexColor.h"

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
    /* "Cut" would read like the menu command of that name. */
    [names addObject: [tid isEqualToString: VETransitionCut] ? @"Hard Cut"
      : [VETransitionModel displayNameForTransitionID: tid]];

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

  /* --- the border of a move --- */
  TransitionPicker *picker = [TransitionPicker sharedPicker];
  NSSlider *borderSlider = [picker valueForKey: @"borderSlider"];
  NSColorWell *borderWell = [picker valueForKey: @"borderColorWell"];
  PASS(borderSlider != nil && borderWell != nil,
       "the picker offers a border width and a colour");

  NSButton *flyTile = nil, *dissolveTile = nil;
  for (NSButton *tile in tiles)
    {
      if ([[tile title] isEqualToString: @"Fly In"])
        flyTile = tile;
      if ([[tile title] isEqualToString: @"Cross Dissolve"])
        dissolveTile = tile;
    }
  PASS(flyTile != nil && dissolveTile != nil, "Fly In and Dissolve are there");

  [NSApp sendAction: [flyTile action] to: [flyTile target] from: flyTile];
  PASS([borderSlider isEnabled] && [borderWell isEnabled],
       "choosing a move offers its border");
  PASS([picker selectedTransition].borderWidth > 0.0,
       "which starts as the one that belongs to the move (%.3f)",
       [picker selectedTransition].borderWidth);

  [borderSlider setDoubleValue: 0.1];
  [NSApp sendAction: [borderSlider action] to: [borderSlider target]
               from: borderSlider];
  PASS(fabs([picker selectedTransition].borderWidth - 0.1) < 1e-9,
       "a width set here belongs to the transition (%.3f)",
       [picker selectedTransition].borderWidth);

  [borderWell setColor: [NSColor redColor]];
  [NSApp sendAction: [borderWell action] to: [borderWell target]
               from: borderWell];
  PASS_EQUAL([picker selectedTransition].borderColorHex, @"#FF0000",
             "and so does a colour");

  [NSApp sendAction: [dissolveTile action] to: [dissolveTile target]
               from: dissolveTile];
  PASS(![borderSlider isEnabled] && ![borderWell isEnabled],
       "a dissolve has no border to set");

  [window orderOut: nil];
  [arp release];
  return 0;
}
