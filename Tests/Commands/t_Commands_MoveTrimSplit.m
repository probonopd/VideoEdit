/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VEMoveClipCommand, VETrimClipCommand and
 * VESplitClipCommand (SPEC 10/12/13): free moves between secondary
 * tracks, magnetic remove+insert moves along the primary storyline,
 * ripple-preserving trims including speed != 1 math, and split with
 * merge-back undo. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEEditingCommands.h"

#define PASS_NEAR(v, want, desc) \
  do { double v_ = (v), w_ = (want); \
       PASS((v_ > w_ - 1e-9) && (v_ < w_ + 1e-9), \
            "%s (got %.12f want %.12f)", desc, v_, w_); } while (0)

static VEClip *AssetClip(NSString *name, double len)
{
  VEClip *c = [VEClip clipWithAssetID:
    [NSString stringWithFormat:@"asset-%@", name]];
  c.sourceIn = 0.0;
  c.sourceOut = len;
  return c;
}

static NSArray *Starts(NSArray<VEClip *> *clips)
{
  NSMutableArray *out = [NSMutableArray array];
  for (VEClip *c in clips)
    [out addObject:@(c.timelineStart)];
  return out;
}

/* The primary line must never develop holes or overlaps after any of
 * these commands. */
static BOOL Contiguous(NSArray<VEClip *> *clips)
{
  double cursor = 0.0;
  for (VEClip *c in clips)
    {
      if ([clips indexOfObject:c] == 0)
        {
          cursor = c.timelineStart;
          continue;
        }
      if (c.timelineStart < cursor - 1e-9)
        return NO;
      cursor = c.timelineEnd;
    }
  return YES;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- move between two secondary tracks --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *o = AssetClip(@"O", 4.0);
    o.timelineStart = 0.0;
    [[tl trackForKind:VETrackKindOverlay] addClip:o];
    VEClip *m = AssetClip(@"M", 6.0);
    m.timelineStart = 1.0;
    [[tl trackForKind:VETrackKindMusic] addClip:m];
    NSDictionary *before = [tl serializedRepresentation];

    VEMoveClipCommand *cmd =
      [[VEMoveClipCommand alloc] initWithTimeline:tl
                                            clipID:o.uniqueID
                                       toTrackKind:VETrackKindMusic
                                            atTime:3.0];
    PASS([cmd execute] == YES, "overlay to music move executes");
    PASS([[tl trackForKind:VETrackKindOverlay].clips count] == 0,
         "source track is empty after the move");
    NSArray<VEClip *> *musicClips = [tl trackForKind:VETrackKindMusic].clips;
    PASS([musicClips count] == 2, "destination holds both clips");
    PASS_NEAR(musicClips[1].timelineStart, 3.0,
              "moved clip sits at its requested time");

    [cmd undo];
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo returns the clip to its old track and position");

    [cmd redo];
    musicClips = [tl trackForKind:VETrackKindMusic].clips;
    PASS_NEAR(musicClips[1].timelineStart, 3.0,
              "redo repeats the move");
  }

  /* --- moving within the main storyline keeps it magnetic --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 4.0);
    VEClip *c = AssetClip(@"C", 3.0);
    [tl appendClipsToMain:@[ a, b, c ]];
    NSDictionary *before = [tl serializedRepresentation];

    VEMoveClipCommand *cmd =
      [[VEMoveClipCommand alloc] initWithTimeline:tl
                                            clipID:b.uniqueID
                                       toTrackKind:VETrackKindMain
                                            atTime:0.0];
    PASS([cmd execute] == YES, "main-to-main move executes");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS_EQUAL(Starts(m), (@[ @0.0, @4.0, @9.0 ]),
               "storyline reordered B,A,C without gaps");
    PASS(Contiguous(m), "moved storyline stays contiguous");
    PASS_NEAR([tl totalDuration], 12.0,
              "total duration unchanged by reorder");

    [cmd undo];
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo rebuilds the original order exactly");

    [cmd redo];
    NSDictionary *afterFirst = [tl serializedRepresentation];
    [cmd undo];
    [cmd redo];
    PASS_EQUAL([tl serializedRepresentation], afterFirst,
               "repeated redo cycles reproduce the same layout");
  }

  /* --- move a main clip out to a secondary track --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 4.0);
    VEClip *c = AssetClip(@"C", 3.0);
    [tl appendClipsToMain:@[ a, b, c ]];
    NSDictionary *before = [tl serializedRepresentation];

    VEMoveClipCommand *cmd =
      [[VEMoveClipCommand alloc] initWithTimeline:tl
                                            clipID:c.uniqueID
                                       toTrackKind:VETrackKindOverlay
                                            atTime:2.0];
    PASS([cmd execute] == YES, "main to overlay move executes");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS_EQUAL(Starts(m), (@[ @0.0, @5.0 ]),
               "remaining storyline closed the gap");
    PASS([[tl trackForKind:VETrackKindOverlay].clips count] == 1,
         "clip now lives on the overlay");
    PASS_NEAR(
      [tl trackForKind:VETrackKindOverlay].clips[0].timelineStart, 2.0,
      "at the requested overlay time");

    [cmd undo];
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo restores three-clip storyline and empty overlay");
  }

  /* --- move a secondary clip into the main storyline --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 3.0);
    [tl appendClipsToMain:@[ a, b ]];
    VEClip *x = AssetClip(@"X", 2.0);
    x.timelineStart = 0.0;
    [[tl trackForKind:VETrackKindOverlay] addClip:x];
    NSDictionary *before = [tl serializedRepresentation];

    VEMoveClipCommand *cmd =
      [[VEMoveClipCommand alloc] initWithTimeline:tl
                                            clipID:x.uniqueID
                                       toTrackKind:VETrackKindMain
                                            atTime:5.0];
    PASS([cmd execute] == YES, "overlay to main move executes");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS([m count] == 3, "X joined the storyline");
    PASS_EQUAL(Starts(m), (@[ @0.0, @5.0, @7.0 ]),
               "inserted between A and B with ripple");
    PASS(Contiguous(m), "storyline contiguous after insertion");
    PASS([[tl trackForKind:VETrackKindOverlay].clips count] == 0,
         "overlay emptied by the move");

    [cmd undo];
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo puts X back on the overlay");
  }

  /* --- invalid moves rejected cleanly --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    [tl appendClipsToMain:@[ a ]];
    NSDictionary *before = [tl serializedRepresentation];

    VEMoveClipCommand *missing =
      [[VEMoveClipCommand alloc] initWithTimeline:tl
                                            clipID:@"no-such-clip"
                                       toTrackKind:VETrackKindOverlay
                                            atTime:0.0];
    PASS([missing isValid] == NO || [missing execute] == NO,
         "unknown clip ID fails");

    VEMoveClipCommand *negative =
      [[VEMoveClipCommand alloc] initWithTimeline:tl
                                            clipID:a.uniqueID
                                       toTrackKind:VETrackKindMusic
                                           atTime:-1.0];
    PASS(negative.isValid == NO, "negative target time fails validation");

    VEMoveClipCommand *badTrack =
      [[VEMoveClipCommand alloc] initWithTimeline:tl
                                            clipID:a.uniqueID
                                       toTrackKind:(VETrackKind)42
                                            atTime:0.0];
    PASS(badTrack.isValid == NO, "unknown track kind fails validation");

    PASS_EQUAL([tl serializedRepresentation], before,
               "nothing mutated by any failed move");

    /* re-positioning onto the identical spot is a valid no-op-ish move */
    VEMoveClipCommand *sameSpot =
      [[VEMoveClipCommand alloc] initWithTimeline:tl
                                            clipID:a.uniqueID
                                       toTrackKind:VETrackKindMain
                                            atTime:0.0];
    PASS([sameSpot execute] == YES, "same-track same-time move succeeds");
    PASS_NEAR(a.timelineStart, 0.0, "position unchanged");
  }

  /* --- left trim on a secondary track keeps the right edge fixed --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *l = AssetClip(@"L", 10.0);
    l.sourceIn = 10.0;
    l.sourceOut = 20.0;
    l.speed = 1.0;
    l.timelineStart = 2.0;
    [[tl trackForKind:VETrackKindOverlay] addClip:l];
    NSDictionary *before = [tl serializedRepresentation];

    VETrimClipCommand *cmd =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                            clipID:l.uniqueID
                                             edge:VETrimEdgeLeft
                                  toBoundaryTime:5.0];
    PASS(cmd.isValid == YES, "trim inside the clip validates");
    PASS([cmd execute] == YES, "left trim executes");
    PASS_NEAR(l.timelineStart, 5.0, "start moved to the boundary");
    PASS_NEAR(l.sourceIn, 13.0, "source in advanced by delta times speed");
    PASS_NEAR(l.timelineEnd, 12.0, "right edge stayed fixed");
    PASS_NEAR(l.sourceOut, 20.0, "source out untouched");

    [cmd undo];
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo restores the untrimmed state");

    [cmd redo];
    PASS_NEAR(l.sourceIn, 13.0, "redo trims again");
  }

  /* --- left trim with speed 2 shifts source in twice as far --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *k = AssetClip(@"K", 10.0);
    k.sourceOut = 20.0;
    k.speed = 2.0;
    k.timelineStart = 0.0;
    [[tl trackForKind:VETrackKindMusic] addClip:k];

    VETrimClipCommand *cmd =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                            clipID:k.uniqueID
                                             edge:VETrimEdgeLeft
                                  toBoundaryTime:4.0];
    PASS([cmd execute] == YES, "speed-2 left trim executes");
    PASS_NEAR(k.sourceIn, 8.0, "delta 4 at speed 2 consumes 8 seconds");
    PASS_NEAR(k.timelineEnd, 10.0, "right edge fixed despite speed");
  }

  /* --- right trim on a secondary track --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *r = AssetClip(@"R", 10.0);
    r.timelineStart = 1.0;
    [[tl trackForKind:VETrackKindTitles] addClip:r];
    NSDictionary *before = [tl serializedRepresentation];

    VETrimClipCommand *cmd =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                            clipID:r.uniqueID
                                             edge:VETrimEdgeRight
                                  toBoundaryTime:8.0];
    PASS([cmd execute] == YES, "right trim executes");
    PASS_NEAR(r.timelineStart, 1.0, "start untouched by right trim");
    PASS_NEAR(r.sourceOut, 7.0, "source out mapped through speed");
    PASS_NEAR(r.timelineEnd, 8.0, "end now at the boundary");

    [cmd undo];
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo brings back the full source range");
  }

  /* --- right trim on main ripples successors --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 4.0);
    VEClip *c = AssetClip(@"C", 3.0);
    [tl appendClipsToMain:@[ a, b, c ]];
    NSDictionary *before = [tl serializedRepresentation];

    VETrimClipCommand *shorten =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                            clipID:b.uniqueID
                                             edge:VETrimEdgeRight
                                  toBoundaryTime:7.0];
    PASS([shorten execute] == YES, "shortening right trim executes");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS_EQUAL(Starts(m), (@[ @0.0, @5.0, @7.0 ]),
               "successor slid left to stay glued");
    PASS(Contiguous(m), "contiguity kept when shortening");
    PASS_NEAR([tl totalDuration], 10.0, "project shrank by two seconds");

    [shorten undo];
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo restores original lengths and positions");
    [shorten redo];
    NSDictionary *afterShorten = [tl serializedRepresentation];
    [shorten undo];
    [shorten redo];
    PASS_EQUAL([tl serializedRepresentation], afterShorten,
               "redo cycle reproduces the trimmed layout");
  }

  /* --- a right trim on main carries other tracks along too --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 4.0);
    VEClip *c = AssetClip(@"C", 3.0);
    [tl appendClipsToMain:@[ a, b, c ]];
    VEClip *before9 = AssetClip(@"Music1", 1.0);
    before9.timelineStart = 3.0;
    [[tl trackForKind:VETrackKindMusic] addClip:before9];
    VEClip *atCut = AssetClip(@"Title1", 1.0);
    atCut.timelineStart = 9.0;
    [[tl trackForKind:VETrackKindTitles] addClip:atCut];

    VETrimClipCommand *shorten =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                            clipID:b.uniqueID
                                             edge:VETrimEdgeRight
                                  toBoundaryTime:7.0];
    PASS([shorten execute] == YES, "the right trim executes");
    PASS_NEAR(atCut.timelineStart, 7.0,
              "a title that started right where c used to shifts back"
              " with it");
    PASS_NEAR(before9.timelineStart, 3.0,
              "music that was already before the cut is untouched");

    [shorten undo];
    PASS_NEAR(atCut.timelineStart, 9.0, "undo puts the title back");
    PASS_NEAR(before9.timelineStart, 3.0, "and leaves the earlier music alone");
  }

  /* --- extending a right trim pushes successors right --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 4.0);
    VEClip *c = AssetClip(@"C", 3.0);
    [tl appendClipsToMain:@[ a, b, c ]];
    NSDictionary *before = [tl serializedRepresentation];

    VETrimClipCommand *extend =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                            clipID:b.uniqueID
                                             edge:VETrimEdgeRight
                                  toBoundaryTime:12.0];
    PASS([extend execute] == YES, "extending right trim executes");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS_EQUAL(Starts(m), (@[ @0.0, @5.0, @12.0 ]),
               "successor pushed right behind grown clip");
    PASS(Contiguous(m), "still contiguous when growing");
    PASS_NEAR([tl totalDuration], 15.0, "project grew by three seconds");

    [extend undo];
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo shrinks everything back");
  }

  /* --- left trim on main keeps the clip glued and pulls followers --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 4.0);
    VEClip *c = AssetClip(@"C", 3.0);
    [tl appendClipsToMain:@[ a, b, c ]];
    NSDictionary *before = [tl serializedRepresentation];

    VETrimClipCommand *cmd =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                            clipID:b.uniqueID
                                             edge:VETrimEdgeLeft
                                  toBoundaryTime:6.0];
    PASS([cmd execute] == YES, "left trim on main executes");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS_NEAR(b.timelineStart, 5.0,
              "trimmed clip stays glued at the boundary");
    PASS_NEAR(b.sourceIn, 1.0, "head content skipped via source in");
    PASS_EQUAL(Starts(m), (@[ @0.0, @5.0, @8.0 ]),
               "followers pulled left over the freed second");
    PASS(Contiguous(m), "no gap opened by the left trim");
    PASS_NEAR([tl totalDuration], 11.0, "one second shorter overall");

    [cmd undo];
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo restores the untouched storyline");
  }

  /* --- a left trim on main carries other tracks along too --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 4.0);
    VEClip *c = AssetClip(@"C", 3.0);
    [tl appendClipsToMain:@[ a, b, c ]];
    VEClip *before = AssetClip(@"Music1", 1.0);
    before.timelineStart = 2.0;
    [[tl trackForKind:VETrackKindMusic] addClip:before];
    VEClip *after = AssetClip(@"Title1", 1.0);
    after.timelineStart = 9.0;
    [[tl trackForKind:VETrackKindTitles] addClip:after];

    VETrimClipCommand *cmd =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                            clipID:b.uniqueID
                                             edge:VETrimEdgeLeft
                                  toBoundaryTime:6.0];
    PASS([cmd execute] == YES, "the left trim executes");
    PASS_NEAR(after.timelineStart, 8.0,
              "a title after the boundary is pulled left with the"
              " storyline it follows");
    PASS_NEAR(before.timelineStart, 2.0,
              "music before the boundary is untouched");

    [cmd undo];
    PASS_NEAR(after.timelineStart, 9.0, "undo puts the title back");
    PASS_NEAR(before.timelineStart, 2.0, "and leaves the earlier music alone");
  }

  /* --- invalid trims are refused without side effects --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 4.0);
    [tl appendClipsToMain:@[ a, b ]];
    NSDictionary *before = [tl serializedRepresentation];

    VETrimClipCommand *beforeStart =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                            clipID:b.uniqueID
                                             edge:VETrimEdgeLeft
                                  toBoundaryTime:4.0];
    PASS(beforeStart.isValid == NO || [beforeStart execute] == NO,
         "boundary before the clip start refused");

    VETrimClipCommand *pastEnd =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                            clipID:b.uniqueID
                                             edge:VETrimEdgeRight
                                  toBoundaryTime:9.0];
    PASS(pastEnd.isValid == NO, "boundary beyond clip end refused");

    VETrimClipCommand *missing =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                            clipID:@"ghost"
                                             edge:VETrimEdgeLeft
                                  toBoundaryTime:6.0];
    PASS(missing.isValid == NO, "unknown clip refused");

    PASS_EQUAL([tl serializedRepresentation], before,
               "failed trims changed nothing");
  }

  /* --- split a main clip and merge it back on undo --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *s = AssetClip(@"S", 10.0);
    [tl appendClipsToMain:@[ s ]];
    NSDictionary *before = [tl serializedRepresentation];

    VESplitClipCommand *cmd =
      [[VESplitClipCommand alloc] initWithTimeline:tl
                                            clipID:s.uniqueID
                                            atTime:4.0];
    PASS(cmd.isValid == YES, "split point inside the clip validates");
    PASS([cmd execute] == YES, "split executes");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS([m count] == 2, "two halves exist");
    PASS_EQUAL(Starts(m), (@[ @0.0, @4.0 ]), "halves sit back to back");
    PASS_NEAR(m[0].sourceOut, 4.0, "left half ends at the cut");
    PASS_NEAR(m[1].sourceIn, 4.0, "right half starts at the cut");
    PASS_NEAR([tl totalDuration], 10.0, "split preserves total length");

    [cmd undo];
    PASS([tl.mainTrack.clips count] == 1, "undo merges back to one clip");
    PASS_EQUAL([tl serializedRepresentation], before,
               "merged clip equals the original pre-split state");

    [cmd redo];
    m = tl.mainTrack.clips;
    PASS([m count] == 2 && Contiguous(m),
         "redo splits into two contiguous halves again");
    PASS_NEAR([tl totalDuration], 10.0, "length stable across redo");
  }

  /* --- split a main clip that another one follows --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VEClip *first = AssetClip(@"first", 4.0);
    VEClip *second = AssetClip(@"second", 4.0);
    [tl appendClipsToMain:@[ first, second ]];
    NSDictionary *before = [tl serializedRepresentation];

    VESplitClipCommand *cmd =
      [[VESplitClipCommand alloc] initWithTimeline:tl
                                            clipID:first.uniqueID
                                            atTime:1.0];
    [cmd execute];
    [cmd undo];
    /* Undo closed the right half's gap and then made the left half
     * whole again, over the clip that followed. */
    PASS_EQUAL(Starts(tl.mainTrack.clips), (@[ @0.0, @4.0 ]),
               "undo leaves the following clip where it was");
    PASS_EQUAL([tl serializedRepresentation], before,
               "and the storyline as it was");
    [cmd release];
  }

  /* --- split a secondary clip --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *t = AssetClip(@"T", 8.0);
    t.timelineStart = 1.0;
    [[tl trackForKind:VETrackKindOverlay] addClip:t];
    NSDictionary *before = [tl serializedRepresentation];

    VESplitClipCommand *cmd =
      [[VESplitClipCommand alloc] initWithTimeline:tl
                                            clipID:t.uniqueID
                                            atTime:5.0];
    PASS([cmd execute] == YES, "secondary split executes");
    NSArray<VEClip *> *oc = [tl trackForKind:VETrackKindOverlay].clips;
    PASS([oc count] == 2, "both halves on the overlay");
    PASS_NEAR(oc[0].timelineStart, 1.0, "left half unmoved");
    PASS_NEAR(oc[1].timelineStart, 5.0, "right half starts at the cut");
    PASS_NEAR(oc[1].timelineEnd, 9.0, "total span unchanged");

    [cmd undo];
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo restores the single overlay clip");
  }

  /* --- invalid split points refused --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *s = AssetClip(@"S", 10.0);
    [tl appendClipsToMain:@[ s ]];
    NSDictionary *before = [tl serializedRepresentation];

    VESplitClipCommand *tooEarly =
      [[VESplitClipCommand alloc] initWithTimeline:tl
                                            clipID:s.uniqueID
                                            atTime:0.05];
    PASS([tooEarly execute] == NO,
         "cut inside the minimum segment refused");

    VESplitClipCommand *tooLate =
      [[VESplitClipCommand alloc] initWithTimeline:tl
                                            clipID:s.uniqueID
                                            atTime:9.97];
    PASS([tooLate execute] == NO, "cut near the end refused");

    VESplitClipCommand *missing =
      [[VESplitClipCommand alloc] initWithTimeline:tl
                                            clipID:@"ghost"
                                            atTime:5.0];
    PASS(missing.isValid == NO, "unknown clip refused");

    PASS_EQUAL([tl serializedRepresentation], before,
               "refused splits left the clip intact");
  }

  /* --- both halves of a split go on showing what the clip showed --- */
  {
    VETimeline *tl = [[VETimeline alloc] init];
    VEClip *c = [VEClip clipWithAssetID:@"a"];
    c.sourceIn = 2.0;
    c.sourceOut = 10.0;
    c.reversed = YES;
    c.fadeInSeconds = 1.0;
    c.fadeOutSeconds = 1.5;
    c.opacityFadeInDuration = 0.5;
    c.opacityFadeOutDuration = 0.7;
    [c.volumeKeyframes setValue:0.0 atTime:0.0];
    [c.volumeKeyframes setValue:0.8 atTime:8.0];
    [tl appendClipsToMain:@[ c ]];
    VESplitClipCommand *split =
      [[VESplitClipCommand alloc] initWithTimeline:tl
                                            clipID:c.uniqueID
                                            atTime:3.0];
    PASS([split execute], "a clip played backwards is split");
    VEClip *right = [tl clipWithID:split.rightClipID];
    PASS_NEAR(c.sourceIn, 7.0, "backwards the first half is the late part");
    PASS_NEAR(c.sourceOut, 10.0, "up to the end of the range");
    PASS_NEAR(right.sourceIn, 2.0, "and the second half the early part");
    PASS_NEAR(right.sourceOut, 7.0, "up to the cut");
    PASS_NEAR([right.volumeKeyframes valueAtTime:0.0], 0.3,
              "the volume goes on where it was at the cut");
    PASS_NEAR([right.volumeKeyframes valueAtTime:5.0], 0.8,
              "and arrives when it did before");
    PASS(c.fadeInSeconds == 1.0 && c.fadeOutSeconds == 0.0
         && right.fadeInSeconds == 0.0 && right.fadeOutSeconds == 1.5,
         "the sound does not fade at the cut");
    PASS(c.opacityFadeOutDuration == 0.0 && right.opacityFadeInDuration == 0.0
         && c.opacityFadeInDuration == 0.5
         && right.opacityFadeOutDuration == 0.7,
         "nor does the picture");
    [split undo];
    PASS_NEAR(c.sourceIn, 2.0, "undo makes the clip whole");
    PASS(c.fadeOutSeconds == 1.5, "with its fade");
    [split redo];
    PASS([tl clipWithID:right.uniqueID] == right,
         "redo brings back the same second half, which later steps need");
    [split release];
    [c release];
    [tl release];
  }

  /* --- a held picture stays the same one --- */
  {
    VETimeline *tl = [[VETimeline alloc] init];
    VEClip *c = [VEClip clipWithAssetID:@"a"];
    c.frozen = YES;
    c.sourceIn = 5.0;
    c.sourceOut = 9.0;
    [tl appendClipsToMain:@[ c ]];
    VETrimClipCommand *trim =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                           clipID:c.uniqueID
                                             edge:VETrimEdgeLeft
                                  toBoundaryTime:1.0];
    PASS([trim execute], "a held picture is trimmed");
    PASS_NEAR(c.sourceIn, 5.0, "to the same picture");
    PASS_NEAR([c timelineDuration], 3.0, "shown shorter");
    [trim release];
    [c release];
    [tl release];
  }

  /* --- what was trimmed off a beginning can be pulled out again --- */
  {
    VETimeline *tl = [[VETimeline alloc] init];
    VEClip *a = [VEClip clipWithAssetID:@"a"];
    a.sourceOut = 4.0;
    VEClip *b = [VEClip clipWithAssetID:@"b"];
    b.sourceIn = 3.0;
    b.sourceOut = 8.0;
    [tl appendClipsToMain:@[ a, b ]];
    VETrimClipCommand *out =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                           clipID:b.uniqueID
                                             edge:VETrimEdgeLeft
                                  toBoundaryTime:2.0];
    PASS([out execute], "the beginning of a clip can be extended");
    PASS_NEAR(b.sourceIn, 1.0, "by the media before it");
    PASS_NEAR(b.timelineStart, 4.0, "on the storyline it stays in its place");
    PASS_NEAR([b timelineDuration], 7.0, "and gets longer");
    [out undo];
    PASS_NEAR(b.sourceIn, 3.0, "undo takes that back");
    [out release];
    VETrimClipCommand *tooFar =
      [[VETrimClipCommand alloc] initWithTimeline:tl
                                           clipID:b.uniqueID
                                             edge:VETrimEdgeLeft
                                  toBoundaryTime:0.5];
    PASS([tooFar execute] == NO, "but not beyond the start of the media");
    [tooFar release];
    [a release];
    [b release];
    [tl release];
  }

  /* --- a clip of a project ends where its media does, whoever trims it --- */
  {
    VEProject *project = [[VEProject alloc] init];
    VEMediaAsset *film = [[[VEMediaAsset alloc] init] autorelease];
    film.mediaType = VEMediaTypeVideo;
    film.durationSeconds = 10.0;
    [project addAsset: film];
    VEMediaAsset *photo = [[[VEMediaAsset alloc] init] autorelease];
    photo.mediaType = VEMediaTypeImage;
    [project addAsset: photo];
    VETimeline *tl = project.timeline;
    VEClip *a = [[VEClip clipWithAssetID: film.uniqueID] autorelease];
    a.sourceIn = 2.0;
    a.sourceOut = 6.0;
    a.speed = 2.0;
    VEClip *b = [[VEClip clipWithAssetID: photo.uniqueID] autorelease];
    b.sourceOut = 5.0;
    [tl appendClipsToMain: @[ a, b ]];
    BOOL (^trims)(VEClip *, VETrimEdge, double) =
      ^BOOL(VEClip *clip, VETrimEdge edge, double time) {
        VETrimClipCommand *trim = [[[VETrimClipCommand alloc]
          initWithTimeline: tl clipID: clip.uniqueID edge: edge
            toBoundaryTime: time] autorelease];
        return [trim isValid] && [trim execute];
      };
    PASS(!trims(a, VETrimEdgeRight, 4.5) && a.sourceOut == 6.0,
         "a clip cannot last longer than its media");
    PASS(trims(a, VETrimEdgeRight, 4.0) && a.sourceOut == 10.0,
         "but until the end of it, twice as fast");
    PASS(trims(b, VETrimEdgeRight, 100.0), "a photo lasts for any time");
    a.reversed = YES;
    a.sourceIn = 1.0;
    a.sourceOut = 9.0;
    [tl packMainTrack];
    PASS(!trims(a, VETrimEdgeLeft, -1.0) && a.sourceOut == 9.0,
         "played backwards it cannot begin after the end of its media");
    PASS(trims(a, VETrimEdgeLeft, -0.5) && a.sourceOut == 10.0,
         "but with it");
    VETimeline *kept = [tl retain];
    [project release];
    PASS([kept mediaLengthOfClip: a] == 0.0,
         "a timeline without its project knows no media");
    [kept release];
  }

  [arp release];
  return 0;
}
