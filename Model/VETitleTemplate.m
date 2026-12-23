/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETitleTemplate.h"
#import "VEClip.h"

@implementation VETitleTemplate

- (instancetype)initWithDictionary:(NSDictionary *)dict
{
  self = [super init];
  if (self != nil)
    {
      _templateID = [dict[@"templateID"] copy];
      _name = [dict[@"name"] copy];
      _templateDescription = [dict[@"description"] copy];
      _fontName = [dict[@"fontName"] copy] ?: @"Helvetica";
      _fontSize = [dict[@"fontSize"] doubleValue] ?: 48;
      _textColorHex = [dict[@"textColorHex"] copy] ?: @"#FFFFFF";
      _backgroundColorHex = [dict[@"backgroundColorHex"] copy] ?: @"#000000";
      _backgroundAlpha = [dict[@"backgroundAlpha"] doubleValue] ?: 1.0;
      _alignment = [dict[@"alignment"] copy] ?: @"center";
      _hasBackground = [dict[@"hasBackground"] boolValue];
      _hasPlate = [dict[@"plate"] boolValue];
      _positionX = [(dict[@"positionX"] ?: @0.5) doubleValue];
      _positionY = [(dict[@"positionY"] ?: @0.5) doubleValue];
      _fadeIn = [dict[@"fadeIn"] doubleValue];
      _fadeOut = [dict[@"fadeOut"] doubleValue];
      _animationDuration = [dict[@"animationDuration"] doubleValue];
    }
  return self;
}

/* Kept for the life of the process: the built-in styles first, then
 * those from the Library folders and from any folder added later. */
static NSMutableArray<VETitleTemplate *> *VETitleTemplatesLoaded(void)
{
  static NSMutableArray<VETitleTemplate *> *templates = nil;
  if (templates != nil)
    return templates;
  templates = [NSMutableArray new];

  /* pathForResource: also finds the resources of an uninstalled tool, which
   * -resourcePath does not point at. */
  NSString *builtIn = [[NSBundle mainBundle] pathForResource: @"TitleTemplates"
                                                      ofType: nil];
  if (builtIn != nil)
    [VETitleTemplate addTemplatesFromDirectory: builtIn];
  for (NSString *library in NSSearchPathForDirectoriesInDomains(
         NSLibraryDirectory, NSAllDomainsMask, YES))
    [VETitleTemplate addTemplatesFromDirectory:
      [library stringByAppendingPathComponent: @"VideoEdit/TitleTemplates"]];
  return templates;
}

+ (NSArray<VETitleTemplate *> *)allTemplates
{
  return [[VETitleTemplatesLoaded() copy] autorelease];
}

+ (NSUInteger)addTemplatesFromDirectory:(NSString *)directory
{
  NSMutableArray<VETitleTemplate *> *templates = VETitleTemplatesLoaded();
  NSUInteger added = 0;
  NSArray *files = [[NSFileManager defaultManager]
                     contentsOfDirectoryAtPath: directory error: NULL];
  for (NSString *file in [files sortedArrayUsingSelector: @selector(compare:)])
    {
      if (![file hasSuffix: @".plist"])
        continue;
      NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:
        [directory stringByAppendingPathComponent: file]];
      NSString *identity = dict[@"templateID"];
      if (![identity isKindOfClass: [NSString class]] || [identity length] == 0)
        continue;
      /* An id that is taken stays with what has it. */
      BOOL taken = NO;
      for (VETitleTemplate *existing in templates)
        if ([existing.templateID isEqualToString: identity])
          taken = YES;
      if (taken)
        continue;

      VETitleTemplate *tmpl = [[VETitleTemplate alloc] initWithDictionary: dict];
      [templates addObject: tmpl];
      [tmpl release];
      added++;
    }
  return added;
}

+ (VETitleTemplate *)templateWithID:(NSString *)templateID
{
  for (VETitleTemplate *tmpl in [self allTemplates])
    {
      if ([tmpl.templateID isEqualToString: templateID])
        return tmpl;
    }
  return nil;
}

@end
