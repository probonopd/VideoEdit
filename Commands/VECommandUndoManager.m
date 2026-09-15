/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECommandUndoManager.h"

#import "VECommandStack.h"

@implementation VECommandUndoManager
{
  VECommandStack *_stack;
  id _target;
  SEL _action;
}

- (instancetype)initWithCommandStack:(VECommandStack *)stack
                              target:(id)target
                         afterChange:(SEL)action
{
  self = [super init];
  if (self != nil)
    {
      _stack = [stack retain];
      _target = target;
      _action = action;
    }
  return self;
}

- (void)dealloc
{
  [_stack release];
  [super dealloc];
}

- (BOOL)canUndo
{
  return [_stack canUndo];
}

- (BOOL)canRedo
{
  return [_stack canRedo];
}

- (void)undo
{
  if (![_stack canUndo])
    return;
  [_stack undo];
  [_target performSelector: _action withObject: self];
}

- (void)redo
{
  if (![_stack canRedo])
    return;
  [_stack redo];
  [_target performSelector: _action withObject: self];
}

/* NSUndoManager reports an empty string, never nil, when there is none. */
- (NSString *)undoActionName
{
  return [_stack topUndoCommandName] ?: @"";
}

- (NSString *)redoActionName
{
  return [_stack topRedoCommandName] ?: @"";
}

@end
