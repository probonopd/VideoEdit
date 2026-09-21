/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEEffect.h"

@implementation VEEffect

- (void)dealloc
{
  [_effectID release];
  [_params release];
  [_filePath release];
  [super dealloc];
}

+ (instancetype)effectWithID:(NSString *)effectID
                      params:(NSDictionary<NSString *, NSNumber *> *)params
{
  VEEffect *e = [[self alloc] init];
  e.effectID = effectID;
  if (params != nil)
    e.params = params;
  return e;
}

+ (instancetype)effectWithSerializedRepresentation:(NSDictionary *)dict
{
  VEEffect *e = [[self alloc] init];
  if (dict != nil)
    {
      NSString *eid = dict[@"effect-id"];
      NSDictionary *p = dict[@"params"];
      if (eid != nil)
        e.effectID = eid;
      NSString *file = dict[@"file"];
      if ([file isKindOfClass: [NSString class]])
        e.filePath = file;
      /* rebuild with string keys so a plist round trip cannot smuggle in
       * non-string keys */
      NSMutableDictionary *clean = [NSMutableDictionary dictionary];
      for (id key in p)
        clean[[key description]] = p[key];
      e.params = clean;
    }
  return e;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _effectID = @"";
      _params = [@{} copy];
    }
  return self;
}

- (double)valueForParameterNamed:(NSString *)name
{
  return [_params[name] doubleValue];
}

- (void)setNumber:(double)value forParameterNamed:(NSString *)name
{
  NSMutableDictionary *p = [_params mutableCopy];
  if (p == nil)
    p = [NSMutableDictionary dictionary];
  p[name] = @(value);
  [p retain];
  [_params release];
  _params = p;
}

- (NSDictionary *)serializedRepresentation
{
  if ([_filePath length] > 0)
    return @{ @"effect-id": _effectID, @"params": _params,
              @"file": _filePath };
  return @{ @"effect-id": _effectID, @"params": _params };
}

- (id)copyWithZone:(NSZone *)zone
{
  VEEffect *copy = [[VEEffect allocWithZone: zone] init];
  copy->_effectID = [_effectID copy];
  copy->_params = [_params copy];
  copy->_filePath = [_filePath copy];
  return copy;
}

- (NSUInteger)hash
{
  return [_effectID hash] ^ [_params hash];
}

- (BOOL)isEqual:(id)object
{
  if (self == object)
    return YES;
  if ([object isKindOfClass: [VEEffect class]] == NO)
    return NO;
  VEEffect *o = object;
  return [_effectID isEqual: o->_effectID]
         && [_params isEqual: o->_params];
}

@end
