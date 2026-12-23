/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESetProjectValueCommand.h"

#import "VEProject.h"

@implementation VESetProjectValueCommand
{
  VEProject *_project;
  NSString *_keyPath;
  id _value;
  id _previous;
}

- (instancetype)initWithProject:(VEProject *)project
                        keyPath:(NSString *)keyPath
                          value:(id)value
                           name:(NSString *)name
{
  self = [super initWithName: name];
  if (self != nil)
    {
      _project = project;
      _keyPath = [keyPath copy];
      _value = [value copy];
      _previous = [[project valueForKeyPath: keyPath] copy];
    }
  return self;
}

- (void)dealloc
{
  [_keyPath release];
  [_value release];
  [_previous release];
  [super dealloc];
}

- (BOOL)isValid
{
  return _project != nil;
}

- (BOOL)execute
{
  [_project setValue: _value forKeyPath: _keyPath];
  return YES;
}

- (void)undo
{
  [_project setValue: _previous forKeyPath: _keyPath];
}

- (BOOL)canCoalesceWithCommand:(VECommand *)command
{
  if (![command isKindOfClass: [VESetProjectValueCommand class]])
    return NO;
  VESetProjectValueCommand *other = (VESetProjectValueCommand *)command;
  if (other->_project != _project
      || ![other->_keyPath isEqualToString: _keyPath])
    return NO;
  return YES;
}

- (BOOL)coalesceWithCommand:(VECommand *)command
{
  if (![self canCoalesceWithCommand: command])
    return NO;
  VESetProjectValueCommand *other = (VESetProjectValueCommand *)command;
  id newer = [other->_value copy];
  [_value release];
  _value = newer;
  return YES;
}

@end
