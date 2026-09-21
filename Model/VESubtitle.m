/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESubtitle.h"

@implementation VESubtitle

+ (instancetype)subtitleWithStart:(double)start
                               end:(double)end
                              text:(NSString *)text
{
  VESubtitle *subtitle = [[self alloc] init];
  subtitle.startTime = start;
  subtitle.endTime = end;
  subtitle.text = text ?: @"";
  return subtitle;
}

+ (instancetype)subtitleWithSerializedRepresentation:(NSDictionary *)dict
{
  if (![dict isKindOfClass: [NSDictionary class]])
    return nil;
  VESubtitle *subtitle = [[self alloc] init];
  subtitle.startTime = [dict[@"start"] doubleValue];
  subtitle.endTime = [dict[@"end"] doubleValue];
  subtitle.text = dict[@"text"] ?: @"";
  NSString *identity = dict[@"unique-id"];
  if ([identity isKindOfClass: [NSString class]] && [identity length] > 0)
    subtitle.uniqueID = identity;
  return subtitle;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      self.uniqueID = [[NSUUID UUID] UUIDString];
      self.text = @"";
    }
  return self;
}

- (void)dealloc
{
  [_uniqueID release];
  [_text release];
  [super dealloc];
}

- (NSDictionary *)serializedRepresentation
{
  return @{ @"unique-id": _uniqueID ?: @"",
            @"start": @(_startTime),
            @"end": @(_endTime),
            @"text": _text ?: @"" };
}

- (id)copyWithZone:(NSZone *)zone
{
  VESubtitle *copy = [[VESubtitle allocWithZone: zone] init];
  copy.uniqueID = _uniqueID;
  copy.startTime = _startTime;
  copy.endTime = _endTime;
  copy.text = _text;
  return copy;
}

@end
