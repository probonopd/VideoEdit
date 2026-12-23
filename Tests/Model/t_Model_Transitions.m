/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Transitions on the primary storyline sit on the boundary between two
 * clips and are stored on the left clip's outgoing slot. A dissolve or a
 * wipe overlaps the two clips by its duration, like in other editors, so
 * the storyline gets shorter; dips to black or white do not overlap. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "../../Model/VEClip.h"
#import "../../Model/VETransitionModel.h"

static VEClip *clipOfLength(double duration)
{
  VEClip *c = [[VEClip clipWithAssetID: @"asset"] autorelease];
  c.sourceIn = 0.0;
  c.sourceOut = duration;
  return c;
}

static VETransitionModel *transition(NSString *transitionID, double duration)
{
  return [[VETransitionModel transitionWithID: transitionID
                              durationSeconds: duration] autorelease];
}

static VETimeline *storyline(NSArray *clips)
{
  VETimeline *tl = [[VETimeline new] autorelease];
  [tl appendClipsToMain: clips];
  return tl;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- which transitions overlap the clips --- */
  {
    PASS([transition(VETransitionDissolve, 1) overlapsClips], "a dissolve overlaps");
    PASS([transition(VETransitionRandomDissolve, 1) overlapsClips], "a random dissolve overlaps");
    PASS([transition(VETransitionWipeLeft, 1) overlapsClips], "a wipe overlaps");
    PASS(![transition(VETransitionFadeToBlack, 1) overlapsClips], "a dip to black does not");
    PASS(![transition(VETransitionFadeToWhite, 1) overlapsClips], "a dip to white does not");
    PASS(![transition(VETransitionCut, 0) overlapsClips], "a cut does not");
  }

  /* --- a dissolve pulls the next clip in by its duration --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b ]);
    a.transitionOut = transition(VETransitionDissolve, 1.0);
    [tl packMainTrack];
    PASS(b.timelineStart == 1.0, "the next clip starts one second earlier");
    PASS([tl totalDuration] == 3.0, "the storyline gets shorter by the overlap");
    PASS([tl overlapAfterClip: a] == 1.0, "the overlap is the dissolve's duration");
    PASS([tl overlapAfterClip: b] == 0.0, "the last clip has nothing to overlap");

    a.transitionOut = nil;
    [tl packMainTrack];
    PASS(b.timelineStart == 2.0, "removing it puts the clip back after the first one");
  }

  /* --- dips keep the length --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b ]);
    a.transitionOut = transition(VETransitionFadeToBlack, 1.0);
    [tl packMainTrack];
    PASS(b.timelineStart == 2.0 && [tl totalDuration] == 4.0,
         "a dip to black does not move the next clip");
  }

  /* --- the overlap never eats more than half of either clip --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(1.0);
    VETimeline *tl = storyline(@[ a, b ]);
    a.transitionOut = transition(VETransitionDissolve, 3.0);
    [tl packMainTrack];
    PASS([tl overlapAfterClip: a] == 0.5, "a too long dissolve is limited by the shorter clip");
    PASS(b.timelineStart == 1.5, "and the clip moves in by that much only");
  }

  /* --- every boundary overlaps on its own --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VEClip *c = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b, c ]);
    a.transitionOut = transition(VETransitionDissolve, 1.0);
    b.transitionOut = transition(VETransitionWipeRight, 0.5);
    [tl packMainTrack];
    PASS(b.timelineStart == 1.0 && c.timelineStart == 2.5,
         "each boundary pulls the following clips in by its own overlap");
  }

  /* --- the transition before a clip is the previous clip's outgoing one --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b ]);
    a.transitionIn = transition(VETransitionFadeFromBlack, 1.0);
    a.transitionOut = transition(VETransitionDissolve, 1.0);
    PASS([tl transitionBeforeClip: b] == a.transitionOut,
         "between two clips it is the left clip's outgoing transition");
    PASS([tl transitionBeforeClip: a] == a.transitionIn,
         "the first clip's own incoming transition fades the storyline in");
    PASS([tl clipBefore: b] == a && [tl clipBefore: a] == nil,
         "clipBefore: finds the storyline neighbour");
  }

  /* --- appending and removing keep the overlaps --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b ]);
    a.transitionOut = transition(VETransitionDissolve, 1.0);
    [tl packMainTrack];
    VEClip *c = clipOfLength(2.0);
    [tl appendClipsToMain: @[ c ]];
    PASS(c.timelineStart == 3.0, "an appended clip starts where the last one ends");

    NSArray *removed = @[ b.uniqueID ];
    [tl removeClipsClosingGap: removed];
    PASS(c.timelineStart == 1.0,
         "after removing the middle clip the dissolve overlaps its new neighbour");
  }

  /* --- splitting keeps each transition on one side --- */
  {
    VEClip *a = clipOfLength(4.0);
    VEClip *b = clipOfLength(2.0);
    VETimeline *tl = storyline(@[ a, b ]);
    a.transitionIn = transition(VETransitionFadeFromBlack, 1.0);
    a.transitionOut = transition(VETransitionDissolve, 1.0);
    [tl packMainTrack];
    NSString *rightID = [tl splitClipWithID: a.uniqueID atTime: 2.0];
    VEClip *right = [tl clipWithID: rightID];
    PASS(a.transitionIn != nil && a.transitionOut == nil,
         "the left half keeps the incoming transition only");
    PASS(right.transitionIn == nil && right.transitionOut != nil,
         "the right half takes over the outgoing one");
    PASS(right.timelineStart == 2.0 && b.timelineStart == 3.0,
         "the cut itself does not overlap, the dissolve still does");
  }

  /* --- what the user is offered --- */
  {
    NSArray *offered = [VETransitionModel offeredTransitionIDs];
    PASS([offered count] == 10 && [offered[0] isEqual: VETransitionCut],
         "ten transitions are offered, starting with the cut");
    PASS(![offered containsObject: VETransitionFadeFromBlack]
         && ![offered containsObject: VETransitionSmoothDissolve],
         "variants that render the same are not offered twice");
    PASS_EQUAL([VETransitionModel displayNameForTransitionID: VETransitionFadeFromWhite],
               @"Dip to White", "older fades get the name of what they do");
    PASS_EXCEPTION([VETransitionModel displayNameForTransitionID: @"nonsense"],
                   NSInvalidArgumentException, "unknown transitions are an error");
  }

  /* --- moves: the new picture travels over the old one --- */
  {
    NSArray *moves = @[ VETransitionSqueeze, VETransitionGrowIn,
                        VETransitionFlyIn ];
    NSArray *offered = [VETransitionModel offeredTransitionIDs];
    for (NSString *move in moves)
      {
        PASS([offered containsObject: move],
             "%s is offered", [[VETransitionModel displayNameForTransitionID: move] UTF8String]);
        PASS([transition(move, 1) overlapsClips],
             "and needs both pictures at once, so it overlaps the clips");
        PASS([VETransitionModel isMoveTransitionID: move],
             "and is a move");
      }
    PASS(![VETransitionModel isMoveTransitionID: VETransitionDissolve]
         && ![VETransitionModel isMoveTransitionID: VETransitionCut]
         && ![VETransitionModel isMoveTransitionID: VETransitionWipeLeft],
         "a dissolve, a cut and a wipe are not moves");
    PASS_EQUAL([VETransitionModel displayNameForTransitionID: VETransitionFlyIn],
               @"Fly In", "the picture that turns in as it arrives is Fly In");
  }

  /* --- the border a move draws around the arriving picture --- */
  {
    VETransitionModel *fly = transition(VETransitionFlyIn, 1);
    PASS(fly.borderWidth > 0.0 && [fly.borderColorHex length] > 0,
         "a fly in comes with a border (%.3f of the height, %@)",
         fly.borderWidth, fly.borderColorHex);
    PASS(transition(VETransitionSqueeze, 1).borderWidth == 0.0
         && transition(VETransitionDissolve, 1).borderWidth == 0.0,
         "a squeeze and a dissolve have none");

    fly.borderWidth = 0.05;
    fly.borderColorHex = @"#FF0000";
    VETransitionModel *loaded = [VETransitionModel
      transitionWithSerializedRepresentation: [fly serializedRepresentation]];
    PASS(loaded.borderWidth == 0.05
         && [loaded.borderColorHex isEqualToString: @"#FF0000"],
         "a border of one's own is saved and loaded (%.3f %@)",
         loaded.borderWidth, loaded.borderColorHex);
    VETransitionModel *copied = [[fly copy] autorelease];
    PASS(copied.borderWidth == 0.05, "and copied");

    VETransitionModel *changed = transition(VETransitionFlyIn, 1);
    changed.borderWidth = 0.09;
    changed.transitionID = VETransitionSqueeze;
    PASS(changed.borderWidth == 0.0,
         "choosing another transition brings the border that belongs to it");

    fly.borderWidth = 2.0;
    PASS(fly.borderWidth <= 0.25,
         "a border can never swallow the picture (%.3f)", fly.borderWidth);
    fly.borderWidth = -1.0;
    PASS(fly.borderWidth == 0.0, "and never less than none");
  }

  /* --- projects saved before boundaries had one owner --- */
  {
    VEClip *a = clipOfLength(2.0);
    VEClip *b = clipOfLength(2.0);
    VEClip *c = clipOfLength(2.0);
    VETimeline *old = storyline(@[ a, b, c ]);
    b.transitionIn = transition(VETransitionDissolve, 1.0);
    b.transitionOut = transition(VETransitionFadeToBlack, 1.0);
    c.transitionIn = transition(VETransitionWipeLeft, 1.0);
    VETimeline *loaded =
      [VETimeline timelineWithSerializedRepresentation: [old serializedRepresentation]];
    VEClip *la = [loaded clipWithID: a.uniqueID];
    VEClip *lb = [loaded clipWithID: b.uniqueID];
    VEClip *lc = [loaded clipWithID: c.uniqueID];
    PASS([la.transitionOut.transitionID isEqual: VETransitionDissolve] && lb.transitionIn == nil,
         "a transition into an inner clip moves to the clip before it");
    PASS([lb.transitionOut.transitionID isEqual: VETransitionFadeToBlack] && lc.transitionIn == nil,
         "where the boundary already has one, the older incoming one is dropped");
    PASS(lb.timelineStart == 1.0, "and the storyline is laid out with the overlap");
    [loaded release];
  }

  /* --- a transition says how long it really plays --- */
  {
    VEClip *a = clipOfLength(4.0);
    VEClip *b = clipOfLength(1.0);
    VEClip *c = clipOfLength(6.0);
    a.transitionIn = transition(VETransitionFadeFromBlack, 3.0);
    a.transitionOut = transition(VETransitionDissolve, 1.0);
    b.transitionOut = transition(VETransitionFadeToBlack, 0.5);
    VETimeline *tl = storyline(@[ a, b, c ]);
    PASS([tl playedLengthOfTransitionAtEdge: VETransitionEdgeIn ofClip: a]
         == 2.0, "at the start of the film up to half of the clip");
    PASS([tl playedLengthOfTransitionAtEdge: VETransitionEdgeOut ofClip: a]
         == 0.5
         && [tl playedLengthOfTransitionAtEdge: VETransitionEdgeIn ofClip: b]
         == 0.5, "between two clips up to half of the shorter one");
    PASS([tl playedLengthOfTransitionAtEdge: VETransitionEdgeOut ofClip: b]
         == 0.5
         && [tl noteOnTransitionAtEdge: VETransitionEdgeOut ofClip: b] == nil,
         "a dip that fits plays as long as it was set");
    b.transitionOut = transition(VETransitionFadeToBlack, 3.0);
    PASS([tl playedLengthOfTransitionAtEdge: VETransitionEdgeOut ofClip: b]
         == 1.0, "a longer one reaches over half of the clip on each side");
    PASS([tl playedLengthOfTransitionAtEdge: VETransitionEdgeOut ofClip: c]
         == 0.0
         && [tl noteOnTransitionAtEdge: VETransitionEdgeOut ofClip: c] == nil,
         "a cut has no length");
    NSString *note =
      [tl noteOnTransitionAtEdge: VETransitionEdgeOut ofClip: a];
    PASS([note rangeOfString: @"0.50 s"].location != NSNotFound
         && [note rangeOfString: @"1.00 s"].location != NSNotFound,
         "a sentence says how long it plays instead of how long");
    VEClip *title = clipOfLength(2.0);
    title.transitionIn = transition(VETransitionDissolve, 3.0);
    [[tl trackForKind: VETrackKindTitles] addClip: title];
    PASS([tl playedLengthOfTransitionAtEdge: VETransitionEdgeIn ofClip: title]
         == 2.0, "on another track it is over when its clip is");
  }

  [arp release];
  return 0;
}
