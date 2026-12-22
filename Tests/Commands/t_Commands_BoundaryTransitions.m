/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Editing commands and storyline transitions: a transition between two
 * clips lands on the left clip's outgoing slot whichever clip it is set
 * from, "Cut" removes it, and every command that changes the storyline
 * keeps dissolve overlaps right through execute, undo and redo. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VETransitionModel.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"

static VEClip *clipOfLength(double duration)
{
  VEClip *c = [[VEClip clipWithAssetID: @"asset"] autorelease];
  c.sourceIn = 0.0;
  c.sourceOut = duration;
  return c;
}

static VETimeline *storyline(NSArray *clips)
{
  VETimeline *tl = [[VETimeline new] autorelease];
  [tl appendClipsToMain: clips];
  return tl;
}

static VECommand *addTransition(VETimeline *tl, VEClip *clip,
                                VETransitionEdge edge, NSString *type,
                                double duration)
{
  return [[[VEAddTransitionCommand alloc] initWithTimeline: tl
                                                    clipID: clip.uniqueID
                                                      edge: edge
                                            transitionType: type
                                           durationSeconds: duration]
           autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- set from the right clip, stored on the left clip --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b ]);
    VECommandStack *stack = [[VECommandStack new] autorelease];
    [stack executeCommand:
      addTransition(tl, b, VETransitionEdgeIn, VETransitionDissolve, 1.0)];
    PASS([a.transitionOut.transitionID isEqual: VETransitionDissolve]
         && b.transitionIn == nil,
         "a transition into a clip is stored on the clip before it");
    PASS(b.timelineStart == 1.0, "and the dissolve overlaps the two clips");
    [stack undo];
    PASS(a.transitionOut == nil && b.timelineStart == 2.0,
         "undo removes it and moves the clip back");
    [stack redo];
    PASS(a.transitionOut != nil && b.timelineStart == 1.0, "redo brings both back");
  }

  /* --- the first clip keeps its own incoming transition --- */
  {
    VEClip *a = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a ]);
    VECommandStack *stack = [[VECommandStack new] autorelease];
    [stack executeCommand:
      addTransition(tl, a, VETransitionEdgeIn, VETransitionFadeFromBlack, 1.0)];
    PASS(a.transitionIn != nil, "the storyline's opening fade stays on its first clip");
  }

  /* --- choosing Cut removes the transition --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b ]);
    VECommandStack *stack = [[VECommandStack new] autorelease];
    [stack executeCommand:
      addTransition(tl, a, VETransitionEdgeOut, VETransitionDissolve, 1.0)];
    [stack executeCommand:
      addTransition(tl, a, VETransitionEdgeOut, VETransitionCut, 0.0)];
    PASS(a.transitionOut == nil && b.timelineStart == 2.0,
         "a cut leaves no transition behind");
    [stack undo];
    PASS(a.transitionOut != nil && b.timelineStart == 1.0,
         "undo brings the dissolve back");
  }

  /* --- removing from the right clip removes the boundary transition --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b ]);
    VECommandStack *stack = [[VECommandStack new] autorelease];
    [stack executeCommand:
      addTransition(tl, a, VETransitionEdgeOut, VETransitionDissolve, 1.0)];
    VERemoveTransitionCommand *remove =
      [[[VERemoveTransitionCommand alloc] initWithTimeline: tl
                                                    clipID: b.uniqueID
                                                      edge: VETransitionEdgeIn]
        autorelease];
    PASS([stack executeCommand: remove], "the transition into a clip can be removed");
    PASS(a.transitionOut == nil && b.timelineStart == 2.0,
         "which takes the boundary transition away");
    [stack undo];
    PASS(a.transitionOut != nil && b.timelineStart == 1.0, "undo restores it");
  }

  /* --- trimming keeps the overlap within the clips --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VEClip *c = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b, c ]);
    VECommandStack *stack = [[VECommandStack new] autorelease];
    [stack executeCommand:
      addTransition(tl, a, VETransitionEdgeOut, VETransitionDissolve, 1.0)];
    VETrimClipCommand *trim =
      [[[VETrimClipCommand alloc] initWithTimeline: tl
                                            clipID: a.uniqueID
                                              edge: VETrimEdgeRight
                                    toBoundaryTime: 1.5] autorelease];
    PASS([stack executeCommand: trim], "the first clip can be trimmed");
    PASS(b.timelineStart == 0.75 && c.timelineStart == 2.75,
         "the overlap shrinks to half of the shorter clip, the rest follows");
    [stack undo];
    PASS(b.timelineStart == 1.0 && c.timelineStart == 3.0,
         "undo restores the full overlap");
  }

  /* --- ripple delete joins the neighbours through the transition --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VEClip *c = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b, c ]);
    VECommandStack *stack = [[VECommandStack new] autorelease];
    [stack executeCommand:
      addTransition(tl, a, VETransitionEdgeOut, VETransitionDissolve, 1.0)];
    VERippleDeleteCommand *ripple =
      [[[VERippleDeleteCommand alloc] initWithTimeline: tl
                                                clipID: b.uniqueID] autorelease];
    PASS([stack executeCommand: ripple], "the middle clip can be ripple deleted");
    PASS(c.timelineStart == 1.0, "the dissolve now overlaps the next clip");
    [stack undo];
    PASS(c.timelineStart == 3.0, "undo puts the middle clip back in between");
  }

  /* --- ripple delete carries music and titles along with the picture --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VEClip *c = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b, c ]);
    VECommandStack *stack = [[VECommandStack new] autorelease];

    /* A title over b, music running under and past it: both were placed
     * to match the picture, so both must move when the picture does. */
    VEClip *title = clipOfLength(1.0);
    title.timelineStart = 2.5;
    [[tl trackForKind: VETrackKindTitles] addClip: title];
    VEClip *early = clipOfLength(1.0);
    early.timelineStart = 0.5;
    [[tl trackForKind: VETrackKindMusic] addClip: early];
    VEClip *music = clipOfLength(3.0);
    music.timelineStart = 2.0;
    [[tl trackForKind: VETrackKindMusic] addClip: music];

    VEClip *later = clipOfLength(1.0);
    later.timelineStart = 4.5;
    [[tl trackForKind: VETrackKindMusic] addClip: later];

    VERippleDeleteCommand *ripple =
      [[[VERippleDeleteCommand alloc] initWithTimeline: tl
                                                clipID: b.uniqueID] autorelease];
    PASS([stack executeCommand: ripple],
         "ripple deleting the middle clip with other tracks present");
    PASS(title.timelineStart == 2.0,
         "the title, which started inside the deleted clip, moves to"
         " the cut, not over an earlier picture (%g)", title.timelineStart);
    PASS(music.timelineStart == 2.0,
         "music that started with the deleted clip starts at the cut (%g)",
         music.timelineStart);
    PASS(later.timelineStart == 2.5,
         "music after the deleted clip keeps its place in the picture (%g)",
         later.timelineStart);
    PASS(early.timelineStart == 0.5,
         "music that was already before the cut is untouched (%g)",
         early.timelineStart);

    [stack undo];
    PASS(title.timelineStart == 2.5 && music.timelineStart == 2.0
         && early.timelineStart == 0.5,
         "undo puts every track back exactly where it was (%g, %g, %g)",
         title.timelineStart, music.timelineStart, early.timelineStart);
  }

  /* --- what lies over a picture goes where the picture goes --- */
  {
    VEClip *a = clipOfLength(3.0);
    VEClip *b = clipOfLength(6.0);
    VEClip *c = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b, c ]);
    VETrack *titles = [tl trackForKind: VETrackKindTitles];
    VETrack *music = [tl trackForKind: VETrackKindMusic];
    VEClip *overB = clipOfLength(1.0);
    overB.timelineStart = 4.0;
    [titles addClip: overB];
    VEClip *overC = clipOfLength(1.0);
    overC.timelineStart = 9.5;
    [titles addClip: overC];
    VEClip *song = clipOfLength(11.0);
    song.timelineStart = 0.0;
    [music addClip: song];
    VECommandStack *stack = [[VECommandStack new] autorelease];

    [stack executeCommand:
      [[[VERemoveClipsCommand alloc] initWithTimeline: tl
                                              clipIDs: @[ a.uniqueID ]] autorelease]];
    PASS(overB.timelineStart == 1.0 && overC.timelineStart == 6.5,
         "deleting the first shot takes the titles along (%g, %g)",
         overB.timelineStart, overC.timelineStart);
    PASS(song.timelineStart == 0.0, "the music still begins with the film");
    [stack undo];
    PASS(overB.timelineStart == 4.0 && overC.timelineStart == 9.5,
         "undo puts them back");

    [stack executeCommand:
      [[[VEMoveClipCommand alloc] initWithTimeline: tl
                                            clipID: c.uniqueID
                                       toTrackKind: VETrackKindMain
                                            atTime: 0.0] autorelease]];
    PASS(c.timelineStart == 0.0 && overC.timelineStart == 0.5
         && overB.timelineStart == 6.0 && song.timelineStart == 0.0,
         "a shot moved to the front brings its title (%g, %g, %g)",
         overC.timelineStart, overB.timelineStart, song.timelineStart);
    [stack undo];

    [stack executeCommand:
      [[[VEAddClipsCommand alloc] initWithTimeline: tl
                                             clips: @[ clipOfLength(5.0) ]
                                      insertAtTime: 3.0] autorelease]];
    PASS(overB.timelineStart == 9.0 && overC.timelineStart == 14.5
         && song.timelineStart == 0.0,
         "a shot put in between moves the titles behind it (%g, %g)",
         overB.timelineStart, overC.timelineStart);
    [stack undo];

    [stack executeCommand:
      [[[VERemoveClipsCommand alloc]
         initWithTimeline: tl
                  clipIDs: @[ b.uniqueID, overB.uniqueID ]] autorelease]];
    PASS([titles.clips count] == 1 && overC.timelineStart == 3.5,
         "a title that is deleted as well is gone");
  }

  /* --- a duplicate goes right after its original, even inside an overlap --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b ]);
    VECommandStack *stack = [[VECommandStack new] autorelease];
    [stack executeCommand:
      addTransition(tl, a, VETransitionEdgeOut, VETransitionDissolve, 1.0)];
    NSArray *ids = @[ a.uniqueID ];
    VEDuplicateClipsCommand *duplicate =
      [[[VEDuplicateClipsCommand alloc] initWithTimeline: tl
                                                 clipIDs: ids] autorelease];
    [stack executeCommand: duplicate];
    VEClip *copy = [tl clipBefore: b];
    PASS(copy != a && [tl clipBefore: copy] == a,
         "the duplicate sits between the original and its next clip");
  }

  /* --- a speed change moves the clips after it --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VEClip *c = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b, c ]);
    VECommandStack *stack = [[VECommandStack new] autorelease];
    VESetSpeedCommand *speed =
      [[[VESetSpeedCommand alloc] initWithTimeline: tl
                                            clipID: b.uniqueID
                                             value: 2.0] autorelease];
    [stack executeCommand: speed];
    PASS(c.timelineStart == 3.0, "a faster clip pulls the following clips in");
    [stack undo];
    PASS(c.timelineStart == 4.0, "undo pushes them back");
  }

  [arp release];
  return 0;
}
