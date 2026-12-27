/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEIcon.h"

@implementation VEIcon

+ (NSImage *)iconNamed:(NSString *)name side:(CGFloat)side
{
  static NSMutableDictionary<NSString *, NSImage *> *icons = nil;
  if (icons == nil)
    icons = [[NSMutableDictionary alloc] init];
  NSString *key = [NSString stringWithFormat: @"%@ %g", name, side];
  NSImage *icon = icons[key];
  if (icon != nil)
    return icon;

  NSString *path = [[NSBundle mainBundle] pathForResource: name
                                                   ofType: @"png"
                                              inDirectory: @"Icons"];
  if (path == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"The icon %@ is missing from the bundle", name];
  icon = [[[NSImage alloc] initWithContentsOfFile: path] autorelease];
  if (icon == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"The icon %@ cannot be read", name];
  [icon setScalesWhenResized: YES];
  [icon setSize: NSMakeSize(side, side)];
  icons[key] = icon;
  return icon;
}

+ (NSImage *)toolbarIconNamed:(NSString *)name
{
  return [self iconNamed: name side: 32.0];
}

+ (NSImage *)buttonIconNamed:(NSString *)name
{
  return [self iconNamed: name side: 16.0];
}

@end
