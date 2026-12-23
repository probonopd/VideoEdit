/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEBatchCommand.h"

NSString * const VEBatchErrorDomain = @"VEBatchErrorDomain";

@implementation VEBatchCommand
{
  NSArray<VECommandBuilder> *_builders;
  NSMutableArray<VECommand *> *_commands;
  BOOL (^_didExecute)(NSUInteger, VECommand *, NSError **);
  NSError *_error;
  NSUInteger _failedIndex;
}

@synthesize didExecute = _didExecute;
@synthesize error = _error;
@synthesize failedIndex = _failedIndex;

- (instancetype)initWithName:(NSString *)name
                    builders:(NSArray<VECommandBuilder> *)builders
{
  self = [super initWithName: name];
  if (self != nil)
    {
      /* A block that stays on the stack of the caller is gone by then. */
      NSMutableArray *kept = [NSMutableArray array];
      for (VECommandBuilder builder in builders)
        [kept addObject: [[builder copy] autorelease]];
      _builders = [kept copy];
      _commands = [NSMutableArray new];
      _failedIndex = NSNotFound;
    }
  return self;
}

- (void)dealloc
{
  [_builders release];
  [_commands release];
  [_didExecute release];
  [_error release];
  [super dealloc];
}

- (NSArray<VECommand *> *)commands
{
  return [[_commands copy] autorelease];
}

- (BOOL)isValid
{
  return [_builders count] > 0 && [_commands count] == 0;
}

- (NSError *)errorOfStep
{
  return [NSError errorWithDomain: VEBatchErrorDomain
                             code: 1
                         userInfo: @{ NSLocalizedDescriptionKey:
    _(@"This step cannot be done with the film as it is.") }];
}

/* The command that was done, or nil with an error that the caller owns. */
- (VECommand *)doStep:(NSUInteger)index error:(NSError **)error
{
  NSError *problem = nil;
  VECommand *command = _builders[index](&problem);
  if (command != nil && (![command isValid] || ![command execute]))
    {
      if ([command isKindOfClass: [VEBatchCommand class]])
        problem = [(VEBatchCommand *)command error];
      command = nil;
    }
  if (command != nil && _didExecute != nil
      && !_didExecute(index, command, &problem))
    {
      [command undo];
      command = nil;
    }
  if (command == nil)
    *error = [(problem ?: [self errorOfStep]) retain];
  return command;
}

- (BOOL)execute
{
  if (![self isValid])
    return NO;
  for (NSUInteger i = 0; i < [_builders count]; i++)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      NSError *problem = nil;
      VECommand *command = [self doStep: i error: &problem];
      if (command != nil)
        [_commands addObject: command];
      [pool release];
      if (command != nil)
        continue;
      [_error release];
      _error = problem;
      _failedIndex = i;
      [self undo];
      [_commands removeAllObjects];
      return NO;
    }
  /* They have served, and hold on to what they were made with. */
  [_builders release];
  _builders = nil;
  self.didExecute = nil;
  return YES;
}

- (void)undo
{
  for (VECommand *command in [_commands reverseObjectEnumerator])
    [command undo];
}

- (void)redo
{
  for (VECommand *command in _commands)
    [command redo];
}

@end
