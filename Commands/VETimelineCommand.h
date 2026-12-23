/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECommandStack.h"

@class VENoteTies;
@class VETimeline;

/* An edit that adds, removes, moves or cuts clips. A subclass only says how
 * the film changes, in -perform. What it was before and what it is
 * afterwards is recorded here, and undo and redo put exactly that back,
 * with the same clip objects: a clip that is there again after a redo is
 * the one later steps refer to, not a new one that looks like it. */
@interface VETimelineCommand : VECommand
{
@protected
  VETimeline *_timeline;
}

/* Changes the film; NO when nothing can be done, which leaves the film as
 * it was. Only for subclasses, called by -execute. */
- (BOOL)perform;

/* Moves the markers and the subtitles along; called by -execute after
 * -perform. An edit that knows better than the storyline where they belong
 * does it here. What it does is undone and repeated with the rest. */
- (void)moveNotes:(VENoteTies *)ties;

@end
