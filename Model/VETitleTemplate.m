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
      _fadeIn = [dict[@"fadeIn"] doubleValue];
      _fadeOut = [dict[@"fadeOut"] doubleValue];
      _animationDuration = [dict[@"animationDuration"] doubleValue];
    }
  return self;
}

+ (NSArray<VETitleTemplate *> *)allTemplates
{
  static NSArray<VETitleTemplate *> *_cachedTemplates = nil;
  if (_cachedTemplates != nil)
    return _cachedTemplates;

  NSMutableArray<VETitleTemplate *> *templates = [NSMutableArray array];
  /* pathForResource: also finds the resources of an uninstalled tool, which
   * -resourcePath does not point at. */
  NSString *templatesPath = [[NSBundle mainBundle] pathForResource: @"TitleTemplates"
                                                            ofType: nil];

  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *files = [fm contentsOfDirectoryAtPath: templatesPath error: nil];
  for (NSString *file in files)
    {
      if (![file hasSuffix: @".plist"])
        continue;

      NSString *fullPath = [templatesPath stringByAppendingPathComponent: file];
      NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile: fullPath];
      if (dict == nil)
        continue;

      VETitleTemplate *tmpl = [[VETitleTemplate alloc] initWithDictionary: dict];
      [templates addObject: tmpl];
      [tmpl release];
    }

  _cachedTemplates = [templates copy];
  return _cachedTemplates;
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
