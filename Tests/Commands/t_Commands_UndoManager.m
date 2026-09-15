/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VECommandUndoManager: Edit > Undo and Redo
 * arrive as NSUndoManager requests and must act on the command stack,
 * where every edit is recorded, then let the owner refresh. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VETimeline.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VECommandUndoManager.h"

@interface ChangeRecorder : NSObject
@property (nonatomic, assign) NSUInteger changes;
- (void)noteChange:(id)sender;
@end

@implementation ChangeRecorder
- (void)noteChange:(id)sender
{
  (void)sender;
  _changes++;
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- undo and redo go to the command stack --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VECommandStack *stack = [[VECommandStack new] autorelease];
    ChangeRecorder *recorder = [[ChangeRecorder new] autorelease];
    VECommandUndoManager *undo =
      [[[VECommandUndoManager alloc] initWithCommandStack: stack
                                                   target: recorder
                                              afterChange: @selector(noteChange:)]
        autorelease];
    NSUInteger before = [tl.tracks count];

    VEAddTrackCommand *add =
      [[[VEAddTrackCommand alloc] initWithTimeline: tl
                                              kind: VETrackKindOverlay
                                         mediaType: VETrackMediaTypeVideo] autorelease];
    [stack executeCommand: add];
    PASS([undo canUndo] && ![undo canRedo], "an executed command can be undone");
    PASS_EQUAL([undo undoActionName], @"Add Track", "the undo action is named after the command");

    [undo undo];
    PASS([tl.tracks count] == before, "undo reverts the command");
    PASS(recorder.changes == 1, "the owner is told once after undo");
    PASS([undo canRedo], "an undone command can be redone");
    PASS_EQUAL([undo redoActionName], @"Add Track", "the redo action is named after the command");

    [undo redo];
    PASS([tl.tracks count] == before + 1, "redo re-applies the command");
    PASS(recorder.changes == 2, "the owner is told once after redo");
  }

  /* --- nothing to undo --- */
  {
    VECommandStack *stack = [[VECommandStack new] autorelease];
    ChangeRecorder *recorder = [[ChangeRecorder new] autorelease];
    VECommandUndoManager *undo =
      [[[VECommandUndoManager alloc] initWithCommandStack: stack
                                                   target: recorder
                                              afterChange: @selector(noteChange:)]
        autorelease];
    PASS(![undo canUndo] && ![undo canRedo], "an empty stack offers nothing");
    PASS_RUNS([undo undo], "undo with an empty stack does not raise");
    PASS_RUNS([undo redo], "redo with an empty stack does not raise");
    PASS(recorder.changes == 0, "and the owner is not told about a change");
  }

  [arp release];
  return 0;
}
