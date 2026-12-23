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
      if (dict[@"enabled"] != nil)
        e.enabled = [dict[@"enabled"] boolValue];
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
      _enabled = YES;
    }
  return self;
}

- (double)valueForParameterNamed:(NSString *)name
{
  return [_params[name] doubleValue];
}

- (void)setNumber:(double)value forParameterNamed:(NSString *)name
{
  NSMutableDictionary *p = [NSMutableDictionary dictionaryWithDictionary:
    _params ?: @{}];
  p[name] = @(value);
  self.params = p;
}

- (NSDictionary *)serializedRepresentation
{
  NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"effect-id": _effectID, @"params": _params }];
  if ([_filePath length] > 0)
    dict[@"file"] = _filePath;
  if (!_enabled)
    dict[@"enabled"] = @NO;
  return dict;
}

- (id)copyWithZone:(NSZone *)zone
{
  VEEffect *copy = [[VEEffect allocWithZone: zone] init];
  copy->_effectID = [_effectID copy];
  copy->_params = [_params copy];
  copy->_filePath = [_filePath copy];
  copy->_enabled = _enabled;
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
         && [_params isEqual: o->_params]
         && (_filePath == o->_filePath
             || [_filePath isEqualToString: o->_filePath])
         && _enabled == o->_enabled;
}

@end
