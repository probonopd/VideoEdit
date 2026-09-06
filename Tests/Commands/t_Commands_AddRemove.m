/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VEAddClipsCommand, VERemoveClipsCommand and
 * VEDuplicateClipsCommand (SPEC 10/12): append and ripple insert on the
 * main storyline, gap-closing removal, secondary-track placement,
 * duplication placement and full undo/redo round trips. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEEffect.h"
#import "VETransitionModel.h"
#import "VEKeyframes.h"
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

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- append to main --- */
  {
    VETimeline *tl = [VETimeline new];
    NSDictionary *emptyState = [tl serializedRepresentation];

    VEAddClipsCommand *cmd =
      [[VEAddClipsCommand alloc] initWithTimeline:tl
                                            clips:@[ AssetClip(@"A", 5.0),
                                                    AssetClip(@"B", 3.0),
                                                    AssetClip(@"C", 4.0) ]];
    PASS([cmd name] != nil, "command carries a default name");
    PASS([cmd execute] == YES, "append executes");

    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS([m count] == 3, "three clips landed on the main track");
    PASS_EQUAL(Starts(m), (@[ @0.0, @5.0, @8.0 ]),
               "appended clips sit back to back");
    PASS_NEAR([tl totalDuration], 12.0, "total duration after append");

    /* the command must add deep copies so caller-held originals never
     * alias timeline state */
    VEClip *originalA = [tl.mainTrack.clips firstObject];
    PASS(originalA.uniqueID != nil, "copy keeps a usable ID");

    [cmd undo];
    PASS([tl.mainTrack.clips count] == 0, "undo removes appended clips");
    PASS_NEAR([tl totalDuration], 0.0, "duration collapses after undo");
    PASS_EQUAL([tl serializedRepresentation], emptyState,
               "undo restores the pristine timeline exactly");

    [cmd redo];
    m = tl.mainTrack.clips;
    PASS([m count] == 3, "redo re-adds all clips");
    PASS_EQUAL(Starts(m), (@[ @0.0, @5.0, @8.0 ]),
               "redo reproduces identical layout");
  }

  /* --- ripple insert at time --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 3.0);
    [tl appendClipsToMain:@[ a, b ]];
    NSDictionary *beforeInsert = [tl serializedRepresentation];

    VEAddClipsCommand *cmd =
      [[VEAddClipsCommand alloc] initWithTimeline:tl
                                            clips:@[ AssetClip(@"C", 4.0) ]
                                    insertAtTime:0.0];
    PASS([cmd execute] == YES, "insert at head executes");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS([m count] == 3, "inserted clip joins the storyline");
    PASS([m[0].uniqueID isEqual:a.uniqueID] == NO,
         "inserted clip is a fresh copy, not the template");
    PASS_EQUAL(Starts(m), (@[ @0.0, @4.0, @9.0 ]),
               "ripple insert shifts later material right");

    [cmd undo];
    PASS_EQUAL(Starts(tl.mainTrack.clips), (@[ @0.0, @5.0 ]),
               "undo slides survivors back left");
    PASS_NEAR([tl totalDuration], 8.0, "duration restored after undo");
    PASS_EQUAL([tl serializedRepresentation], beforeInsert,
               "undo state equals pre-insert state byte for byte");
  }

  /* --- insert landing inside a clip snaps to that clip's end --- */
  {
    VETimeline *tl = [VETimeline new];
    [tl appendClipsToMain:@[ AssetClip(@"A", 5.0), AssetClip(@"B", 3.0) ]];

    VEAddClipsCommand *cmd =
      [[VEAddClipsCommand alloc] initWithTimeline:tl
                                            clips:@[ AssetClip(@"D", 2.0) ]
                                    insertAtTime:2.0];
    PASS([cmd execute] == YES, "mid-storyline insert executes");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS_EQUAL(Starts(m), (@[ @0.0, @5.0, @7.0 ]),
               "insert point snapped to A's end, B pushed after D");
    PASS_NEAR([tl totalDuration], 10.0, "no overlap after snap");
  }

  /* --- secondary track placement --- */
  {
    VETimeline *tl = [VETimeline new];
    [tl appendClipsToMain:@[ AssetClip(@"A", 5.0) ]];
    NSDictionary *before = [tl serializedRepresentation];

    VEAddClipsCommand *cmd =
      [[VEAddClipsCommand alloc] initWithTimeline:tl
                                            clips:@[ AssetClip(@"X", 4.0) ]
                                         onTrack:VETrackKindOverlay
                                          atTime:2.0];
    PASS([cmd execute] == YES, "overlay placement executes");
    PASS([[tl trackForKind:VETrackKindOverlay].clips count] == 1,
         "clip sits on the overlay track");
    PASS_NEAR(
      [tl trackForKind:VETrackKindOverlay].clips[0].timelineStart, 2.0,
      "secondary clip keeps its requested start");
    PASS([tl.mainTrack.clips count] == 1,
         "main storyline untouched by secondary add");

    [cmd undo];
    PASS([[tl trackForKind:VETrackKindOverlay].clips count] == 0,
         "undo drops the overlay clip");
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo restores exact prior state");

    [cmd redo];
    PASS_NEAR(
      [tl trackForKind:VETrackKindOverlay].clips[0].timelineStart, 2.0,
      "redo places the clip at the same time again");
  }

  /* --- remove single main clip closes the gap --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 3.0);
    VEClip *c = AssetClip(@"C", 4.0);
    b.transitionOut =
      [VETransitionModel transitionWithID:VETransitionDissolve
                           durationSeconds:0.5];
    [b.effects addObject:[VEEffect effectWithID:@"brightness"
                                         params:@{ @"level": @1.5 }]];
    [b.volumeKeyframes setValue:0.3 atTime:1.0];
    [tl appendClipsToMain:@[ a, b, c ]];
    NSDictionary *fullState = [tl serializedRepresentation];

    VERemoveClipsCommand *cmd =
      [[VERemoveClipsCommand alloc] initWithTimeline:tl
                                             clipIDs:@[ b.uniqueID ]];
    PASS([cmd execute] == YES, "remove executes");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS([m count] == 2, "B gone from the storyline");
    PASS_EQUAL(Starts(m), (@[ @0.0, @5.0 ]),
               "survivors slid left so no gap remains");
    PASS_NEAR([tl totalDuration], 9.0, "duration shrank by removed length");

    [cmd undo];
    PASS([tl.mainTrack.clips count] == 3,
         "undo brings B back");
    PASS_EQUAL([tl serializedRepresentation], fullState,
               "undo restores effects/keyframes/transitions of B too");

    [cmd redo];
    m = tl.mainTrack.clips;
    PASS([m count] == 2 && EQ(m[0].timelineStart, 0.0)
           && EQ(m[1].timelineStart, 5.0),
         "redo removes B with gap closing once more");
  }

  /* --- scattered multi-remove still restores exactly --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 3.0);
    VEClip *c = AssetClip(@"C", 4.0);
    VEClip *d = AssetClip(@"D", 2.0);
    [tl appendClipsToMain:@[ a, b, c, d ]];
    NSDictionary *before = [tl serializedRepresentation];

    VERemoveClipsCommand *cmd =
      [[VERemoveClipsCommand alloc] initWithTimeline:tl
                                             clipIDs:@[ a.uniqueID,
                                                        c.uniqueID ]];
    PASS([cmd execute] == YES, "scattered removal executes");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS([m count] == 2, "two clips remain");
    PASS_EQUAL(Starts(m), (@[ @0.0, @3.0 ]),
               "B and D close up contiguously");
    PASS_NEAR([tl totalDuration], 5.0, "total reflects survivors only");

    [cmd undo];
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo rebuilds the exact pre-removal layout");
  }

  /* --- unknown IDs are rejected without side effects --- */
  {
    VETimeline *tl = [VETimeline new];
    [tl appendClipsToMain:@[ AssetClip(@"A", 5.0) ]];
    NSDictionary *before = [tl serializedRepresentation];

    VERemoveClipsCommand *cmd =
      [[VERemoveClipsCommand alloc] initWithTimeline:tl
                                             clipIDs:@[ @"missing-id" ]];
    PASS(cmd.isValid == NO || [cmd execute] == NO,
         "unknown clip ID fails validation or execution");
    PASS_EQUAL([tl serializedRepresentation], before,
               "failed remove mutated nothing");
  }

  /* --- remove and restore a secondary clip --- */
  {
    VETimeline *tl = [VETimeline new];
    VETrack *overlay = [tl trackForKind:VETrackKindOverlay];
    VEClip *x = AssetClip(@"X", 4.0);
    x.timelineStart = 2.0;
    [overlay addClip:x];
    NSDictionary *before = [tl serializedRepresentation];

    VERemoveClipsCommand *cmd =
      [[VERemoveClipsCommand alloc] initWithTimeline:tl
                                             clipIDs:@[ x.uniqueID ]];
    PASS([cmd execute] == YES, "secondary drop executes");
    PASS([overlay.clips count] == 0, "overlay empty after drop");

    [cmd undo];
    PASS([overlay.clips count] == 1, "undo puts X back");
    PASS_NEAR(overlay.clips[0].timelineStart, 2.0,
              "X returns to its exact position");
    PASS_EQUAL([tl serializedRepresentation], before,
               "state identical to before the drop");

    [cmd redo];
    PASS([overlay.clips count] == 0, "redo drops it again");
  }

  /* --- mixed remove across tracks --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 3.0);
    [tl appendClipsToMain:@[ a, b ]];
    VEClip *x = AssetClip(@"X", 4.0);
    x.timelineStart = 1.0;
    [[tl trackForKind:VETrackKindMusic] addClip:x];
    NSDictionary *before = [tl serializedRepresentation];

    VERemoveClipsCommand *cmd =
      [[VERemoveClipsCommand alloc]
        initWithTimeline:tl
                clipIDs:@[ a.uniqueID, x.uniqueID ]];
    PASS([cmd execute] == YES, "mixed-track removal executes");
    PASS([tl.mainTrack.clips count] == 1, "main lost A");
    PASS([[tl trackForKind:VETrackKindMusic].clips count] == 0,
         "music track lost X");

    [cmd undo];
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo restores both tracks exactly");
  }

  /* --- duplicate a main clip right after its original --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 3.0);
    [tl appendClipsToMain:@[ a, b ]];
    NSDictionary *before = [tl serializedRepresentation];

    VEDuplicateClipsCommand *cmd =
      [[VEDuplicateClipsCommand alloc] initWithTimeline:tl
                                                clipIDs:@[ b.uniqueID ]];
    PASS([cmd execute] == YES, "duplicate executes");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS([m count] == 3, "duplicate joined the storyline");
    PASS_EQUAL(Starts(m), (@[ @0.0, @5.0, @8.0 ]),
               "duplicate placed directly after its original");
    PASS([m[2].uniqueID isEqual:b.uniqueID] == NO,
         "duplicate carries its own fresh ID");
    PASS(EQ(m[2].sourceOut, 3.0), "duplicate copies source range");
    PASS_NEAR([tl totalDuration], 11.0, "storyline grew by duplicate");

    [cmd undo];
    PASS_EQUAL([tl serializedRepresentation], before,
               "undo removes the duplicate cleanly");
    PASS([tl.mainTrack.clips count] == 2,
         "storyline back to two clips");

    [cmd redo];
    PASS_NEAR([tl totalDuration], 11.0, "redo duplicates again");
  }

  /* --- duplicating several mains inserts after each original --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = AssetClip(@"A", 5.0);
    VEClip *b = AssetClip(@"B", 3.0);
    [tl appendClipsToMain:@[ a, b ]];

    VEDuplicateClipsCommand *cmd =
      [[VEDuplicateClipsCommand alloc]
        initWithTimeline:tl
                clipIDs:@[ a.uniqueID, b.uniqueID ]];
    PASS([cmd execute] == YES, "multi duplicate executes");
    PASS_EQUAL(Starts(tl.mainTrack.clips),
               (@[ @0.0, @5.0, @10.0, @13.0 ]),
               "each duplicate follows its own original");
    PASS_NEAR([tl totalDuration], 16.0, "four segments total");
  }

  /* --- duplicate a secondary clip offset on its own track --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *x = AssetClip(@"X", 4.0);
    x.timelineStart = 1.0;
    [[tl trackForKind:VETrackKindOverlay] addClip:x];
    NSDictionary *before = [tl serializedRepresentation];

    VEDuplicateClipsCommand *cmd =
      [[VEDuplicateClipsCommand alloc] initWithTimeline:tl
                                                clipIDs:@[ x.uniqueID ]];
    PASS([cmd execute] == YES, "secondary duplicate executes");
    VETrack *overlay = [tl trackForKind:VETrackKindOverlay];
    PASS([overlay.clips count] == 2, "copy sits beside the original");
    PASS_NEAR(overlay.clips[1].timelineStart, 5.0,
              "offset by the original's length");

    [cmd undo];
    PASS([overlay.clips count] == 1, "undo drops only the copy");
    PASS_NEAR(overlay.clips[0].timelineStart, 1.0,
              "original untouched at its position");
    PASS_EQUAL([tl serializedRepresentation], before,
               "exact restore of the single-clip track");
  }

  [arp release];
  return 0;
}
