/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Posted after every successful state change of a command stack
 * (execute, undo, redo, removeAllCommands). Failed executions are not
 * changes and stay silent. The notification object is the stack. */
extern NSString * const VECommandStackDidChangeNotification;

/* Base class for all editor commands (SPEC 14). A command mutates the
 * model directly; it never talks to MLT or to views. Subclasses must
 * override -execute; undo/redo/isValid/coalesce have safe defaults.
 * Structural commands can rely on the default -redo (their -execute is
 * deterministic from a restored state); property commands should
 * override -redo so replaying does not recapture old values. */
@interface VECommand : NSObject

@property (nonatomic, readonly, copy) NSString *name;

- (instancetype)initWithName:(NSString *)name;

/* Applies the change. Returns NO on refusal; a refused execute must
 * leave the model completely untouched so callers can treat failure as
 * atomic. Default: YES (a no-op command succeeds). */
- (BOOL)execute;

/* Reverts exactly what -execute changed. */
- (void)undo;

/* Re-applies after an -undo. Default routes through -execute. */
- (void)redo;

/* Cheap pre-check used by the stack before executing. Default: YES. */
- (BOOL)isValid;

/* Called by the stack with the incoming command while self sits on top
 * of the undo history. Returning YES absorbs the incoming command into
 * the same undo step (the caller then drops it). Default: NO. */
- (BOOL)coalesceWithCommand:(VECommand *)command;

/* Whether -coalesceWithCommand: would merge, without doing it. A group asks
 * all its parts before it merges any. Default: NO. */
- (BOOL)canCoalesceWithCommand:(VECommand *)command;

/* Asked after a merge. YES for an edit that moves other clips as well: the
 * places these took on the way are not those that the last value gives, so
 * the stack takes the merged command back and does it again. Default: NO. */
- (BOOL)repeatsAfterMerge;

@end

/* LIFO undo/redo history. The stack owns commands but not the model;
 * engine resynchronization happens outside this layer via the change
 * notification. */
@interface VECommandStack : NSObject

@property (nonatomic, readonly) BOOL canUndo;
@property (nonatomic, readonly) BOOL canRedo;
@property (nonatomic, readonly, copy) NSString *topUndoCommandName;
/* The command that -undo takes back, or nil: to find out whose step it is,
 * which its name does not tell. */
@property (nonatomic, readonly) VECommand *topUndoCommand;
@property (nonatomic, readonly, copy) NSString *topRedoCommandName;

/* Executes, then pushes onto the undo history (clearing redo). When the
 * current top absorbs the executed command via coalescing, no extra
 * entry is pushed. Returns NO without touching any stacks when isValid
 * fails or execute fails. */
- (BOOL)executeCommand:(VECommand *)command;

/* The next command starts an undo step of its own even when it could merge
 * with the top one: call it when a gesture ends, such as a slider being let
 * go, so that two drags of the same slider are two steps. Undo and redo do
 * it as well. */
- (void)endCoalescing;

- (void)undo;
- (void)redo;

- (void)removeAllCommands;

@end
