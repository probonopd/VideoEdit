/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECommandStack.h"

NSString * const VECommandStackDidChangeNotification =
  @"VECommandStackDidChangeNotification";

@implementation VECommand
{
  NSString *_name;
}

- (instancetype)initWithName:(NSString *)name
{
  self = [super init];
  if (self != nil)
    _name = [name copy];
  return self;
}

- (void)dealloc
{
  [_name release];
  [super dealloc];
}

- (NSString *)name
{
  return _name;
}

- (BOOL)execute
{
  return YES;
}

- (void)undo
{
}

- (void)redo
{
  /* structural commands are deterministic from a restored state, so the
   * plain re-run is the correct replay for them */
  [self execute];
}

- (BOOL)isValid
{
  return YES;
}

- (BOOL)canCoalesceWithCommand:(VECommand *)command
{
  return NO;
}

- (BOOL)coalesceWithCommand:(VECommand *)command
{
  return NO;
}

- (BOOL)repeatsAfterMerge
{
  return NO;
}

@end

@implementation VECommandStack
{
  NSMutableArray<VECommand *> *_undoStack;
  NSMutableArray<VECommand *> *_redoStack;
  BOOL _topMayMerge;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _undoStack = [NSMutableArray new];
      _redoStack = [NSMutableArray new];
    }
  return self;
}

- (BOOL)canUndo
{
  return [_undoStack count] > 0;
}

- (BOOL)canRedo
{
  return [_redoStack count] > 0;
}

- (VECommand *)topUndoCommand
{
  return [_undoStack lastObject];
}

- (NSString *)topUndoCommandName
{
  return [_undoStack lastObject].name;
}

- (NSString *)topRedoCommandName
{
  return [_redoStack lastObject].name;
}

/* Coalescing happens after a successful execute so the incoming command
 * already carries its applied value; a failed execute therefore never
 * corrupts the merged step. */
- (BOOL)executeCommand:(VECommand *)command
{
  if (command == nil || [command isValid] == NO)
    return NO;

  if ([command execute] == NO)
    return NO;

  BOOL merged = _topMayMerge
    && [[_undoStack lastObject] coalesceWithCommand:command];
  if (merged == NO)
    [_undoStack addObject:command];
  else if ([[_undoStack lastObject] repeatsAfterMerge])
    {
      [[_undoStack lastObject] undo];
      [[_undoStack lastObject] redo];
    }
  _topMayMerge = YES;

  /* any new execution invalidates everything on the redo branch */
  [_redoStack removeAllObjects];

  [[NSNotificationCenter defaultCenter]
    postNotificationName:VECommandStackDidChangeNotification
                  object:self];
  return YES;
}

- (void)endCoalescing
{
  _topMayMerge = NO;
}

- (void)undo
{
  if ([_undoStack count] == 0)
    return;
  [self endCoalescing];

  /* Callers release a command right after executing it, so the stack is
   * usually its only owner: it must reach the other stack before it
   * leaves this one, or removing it frees it. */
  VECommand *command = [_undoStack lastObject];
  [command undo];
  [_redoStack addObject:command];
  [_undoStack removeLastObject];

  [[NSNotificationCenter defaultCenter]
    postNotificationName:VECommandStackDidChangeNotification
                  object:self];
}

- (void)redo
{
  if ([_redoStack count] == 0)
    return;
  [self endCoalescing];

  VECommand *command = [_redoStack lastObject];
  [command redo];
  [_undoStack addObject:command];
  [_redoStack removeLastObject];

  [[NSNotificationCenter defaultCenter]
    postNotificationName:VECommandStackDidChangeNotification
                  object:self];
}

- (void)removeAllCommands
{
  [_undoStack removeAllObjects];
  [_redoStack removeAllObjects];

  [[NSNotificationCenter defaultCenter]
    postNotificationName:VECommandStackDidChangeNotification
                  object:self];
}

@end
