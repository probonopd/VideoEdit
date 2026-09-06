/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProjectMetadata.h"

@implementation VEProjectMetadata

+ (instancetype)metadata
{
  VEProjectMetadata *m = [[self alloc] init];
  m.author = NSUserName();
  m.creationDate = [NSDate date];
  m.modificationDate = [NSDate date];
  m.tags = @[];
  m.notes = @"";
  return m;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _author = [NSUserName() copy];
      _creationDate = [[NSDate date] retain];
      _modificationDate = [[NSDate date] retain];
      _tags = [@[] copy];
      _notes = [@"" copy];
    }
  return self;
}

+ (instancetype)metadataWithSerializedRepresentation:(NSDictionary *)dict
{
  VEProjectMetadata *m = [[self alloc] init];
  if (dict != nil)
    {
      m.author = dict[@"author"];
      if ([dict[@"projectDescription"] isKindOfClass: [NSString class]])
        m.projectDescription = dict[@"projectDescription"];
      if ([dict[@"creationDate"] isKindOfClass: [NSDate class]])
        m.creationDate = dict[@"creationDate"];
      else if (dict[@"creationDate"] != nil)
        m.creationDate = [NSDate dateWithTimeIntervalSince1970: [dict[@"creationDate"] doubleValue]];
      if ([dict[@"modificationDate"] isKindOfClass: [NSDate class]])
        m.modificationDate = dict[@"modificationDate"];
      else if (dict[@"modificationDate"] != nil)
        m.modificationDate = [NSDate dateWithTimeIntervalSince1970: [dict[@"modificationDate"] doubleValue]];
      if ([dict[@"tags"] isKindOfClass: [NSArray class]])
        m.tags = dict[@"tags"];
      if ([dict[@"notes"] isKindOfClass: [NSString class]])
        m.notes = dict[@"notes"];
    }
  return m;
}

- (NSDictionary *)serializedRepresentation
{
  NSMutableDictionary *dict = [NSMutableDictionary dictionary];
  if (_author != nil)
    dict[@"author"] = _author;
  if (_projectDescription != nil)
    dict[@"projectDescription"] = _projectDescription;
  if (_creationDate != nil)
    dict[@"creationDate"] = @([_creationDate timeIntervalSince1970]);
  if (_modificationDate != nil)
    dict[@"modificationDate"] = @([_modificationDate timeIntervalSince1970]);
  if (_tags != nil)
    dict[@"tags"] = _tags;
  if (_notes != nil && [_notes length] > 0)
    dict[@"notes"] = _notes;
  return dict;
}

- (id)copyWithZone:(NSZone *)zone
{
  VEProjectMetadata *copy = [[VEProjectMetadata allocWithZone: zone] init];
  copy->_author = [_author copyWithZone: zone];
  copy->_projectDescription = [_projectDescription copyWithZone: zone];
  copy->_creationDate = [_creationDate copyWithZone: zone];
  copy->_modificationDate = [_modificationDate copyWithZone: zone];
  copy->_tags = [_tags copyWithZone: zone];
  copy->_notes = [_notes copyWithZone: zone];
  return copy;
}

- (void)dealloc
{
  [_author release];
  [_projectDescription release];
  [_creationDate release];
  [_modificationDate release];
  [_tags release];
  [_notes release];
  [super dealloc];
}

@end
