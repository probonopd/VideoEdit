/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VELabelColors.h"

@implementation VELabelColors

+ (void)addChoicesToMenu:(NSMenu *)menu target:(id)target action:(SEL)action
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
        [item setRepresentedObject: choice[1]];
      [item setTarget: target];
      [menu addItem: item];
      [item release];
    }
}

@end
