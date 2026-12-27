/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMenuChoices.h"
#import "VEAutoMotionPreset.h"
#import "VEClip.h"
#import "VELook.h"

@implementation VEMenuChoices

+ (NSImage *)swatchOfColor:(NSString *)hex
{
  NSRect square = NSMakeRect(0, 0, 12, 12);
  NSImage *swatch = [[NSImage alloc] initWithSize: square.size];
  [swatch lockFocus];
  [[NSColor colorWithCalibratedWhite: 0.35 alpha: 1.0] set];
  NSRectFill(square);
  [[VELook colorFromHex: hex] set];
  NSRectFill(NSInsetRect(square, 1, 1));
  [swatch unlockFocus];
  return [swatch autorelease];
}

+ (void)addLabelColorsToMenu:(NSMenu *)menu target:(id)target action:(SEL)action
{
  NSArray *choices = @[
    @[ _(@"None"), [NSNull null] ],
    @[ _(@"Red"), @"FF0000" ],
    @[ _(@"Orange"), @"FFA500" ],
    @[ _(@"Yellow"), @"FFFF00" ],
    @[ _(@"Green"), @"00FF00" ],
    @[ _(@"Blue"), @"0000FF" ],
    @[ _(@"Purple"), @"800080" ],
    @[ _(@"Gray"), @"808080" ]
  ];
  for (NSArray *choice in choices)
    {
      NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: choice[0]
                                                    action: action
                                             keyEquivalent: @""];
      if (choice[1] != [NSNull null])
        {
          [item setRepresentedObject: choice[1]];
          [item setImage: [self swatchOfColor: choice[1]]];
        }
      [item setTarget: target];
      [menu addItem: item];
      [item release];
    }
}

+ (void)addMotionPresetsToMenu:(NSMenu *)menu
{
  for (NSNumber *preset in @[ @(VEAutoMotionPresetNone),
                              @(VEAutoMotionPresetSlowZoomIn),
                              @(VEAutoMotionPresetSlowZoomOut),
                              @(VEAutoMotionPresetPanLeft),
                              @(VEAutoMotionPresetPanRight),
                              @(VEAutoMotionPresetPanAndZoom) ])
    {
      NSMenuItem *item =
        [[NSMenuItem alloc] initWithTitle:
                              _(VEAutoMotionPresetGetTitle([preset integerValue]))
                                   action: NULL
                            keyEquivalent: @""];
      [item setTag: [preset integerValue]];
      /* These menus belong to popup buttons, which draw the selected item's
       * on-state image in their own title, a check mark before "None";
       * NSPopUpButton clears it on the items it makes itself, so it is
       * cleared here too. */
      [item setOnStateImage: nil];
      [item setMixedStateImage: nil];
      [menu addItem: item];
      [item release];
    }
}

+ (NSArray<NSArray *> *)labelColorChoices
{
  static NSArray<NSArray *> *choices = nil;
  if (choices == nil)
    {
      NSMenu *menu = [[NSMenu alloc] init];
      [self addLabelColorsToMenu: menu target: nil action: NULL];
      NSMutableArray *all = [NSMutableArray array];
      for (NSMenuItem *item in [menu itemArray])
        [all addObject: @[ [item title],
                           [item representedObject] ?: @([item tag]) ]];
      [menu release];
      choices = [all copy];
    }
  return choices;
}

+ (NSArray<NSArray *> *)motionPresetChoices
{
  static NSArray<NSArray *> *choices = nil;
  if (choices == nil)
    {
      NSMenu *menu = [[NSMenu alloc] init];
      [self addMotionPresetsToMenu: menu];
      NSMutableArray *all = [NSMutableArray array];
      for (NSMenuItem *item in [menu itemArray])
        [all addObject: @[ [item title], @([item tag]) ]];
      [menu release];
      choices = [all copy];
    }
  return choices;
}

+ (NSString *)ownMotionOfTitlePayload:(NSDictionary *)payload
{
  if ([payload[VETitleAnimationDurationKey] doubleValue] <= 0.0)
    return _(@"None");
  return [payload[VETitleTextKey] rangeOfString: @"\n"].location == NSNotFound
    ? _(@"Slide In") : _(@"Roll");
}

@end
