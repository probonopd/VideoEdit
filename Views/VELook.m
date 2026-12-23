/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VELook.h"

#import <GNUstepGUI/GSTheme.h>

@implementation VELook

+ (BOOL)hasBuiltInTheme
{
  /* Every other theme is a subclass in a bundle of its own. */
  return [[GSTheme theme] isMemberOfClass: [GSTheme class]];
}

+ (NSBezelStyle)pushButtonBezelStyle
{
  return [self hasBuiltInTheme] ? NSRegularSquareBezelStyle
                                : NSRoundedBezelStyle;
}

@end
