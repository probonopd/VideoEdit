/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VETimeline primary-storyline primitives
 * (SPEC sections 9, 10): append, ripple insert, gap-closing removal,
 * speed-aware split, free positioning on secondary tracks, range queries
 * and total duration. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "../../Model/VEClip.h"
#import "../../Model/VETimeRange.h"

#define PASS_NEAR(v, want, desc) \
  do { double v_ = (v), w_ = (want); \
       PASS((v_ > w_ - 1e-9) && (v_ < w_ + 1e-9), \
            "%s (got %.12f want %.12f)", desc, v_, w_); } while (0)

static VETrack *trackOf(VETimeline *tl, VETrackKind kind)
{
  return [tl trackForKind: kind];
}

static VEClip *clipNamed(NSString *name, double duration)
{
  VEClip *c = [VEClip new];
  c.assetID = [NSString stringWithFormat: @"asset-%@", name];
  c.sourceIn = 0.0;
  c.sourceOut = duration;
  return c;
}

static BOOL startsMatch(NSArray<VEClip *> *clips, double s0, double s1,
                        double s2)
{
  if ([clips count] < 3)
    return NO;
  return EQ(clips[0].timelineStart, s0)
         && EQ(clips[1].timelineStart, s1)
         && EQ(clips[2].timelineStart, s2);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- track setup --- */
  {
    VETimeline *tl = [VETimeline new];
    PASS([tl.tracks count] == 4, "timeline has four fixed tracks");
    PASS([tl.tracks[0] kind] == VETrackKindOverlay, "first track overlay");
    PASS([tl.tracks[1] kind] == VETrackKindMain, "second track main");
    PASS([tl.tracks[2] kind] == VETrackKindMusic, "third track music");
    PASS([tl.tracks[3] kind] == VETrackKindTitles, "fourth track titles");
    PASS(tl.mainTrack != nil, "mainTrack accessor works");
  }

  /* --- append builds back-to-back order --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = clipNamed(@"A", 5.0);
    VEClip *b = clipNamed(@"B", 3.0);
    VEClip *c = clipNamed(@"C", 4.0);
    [tl appendClipsToMain: @[ a ]];
    [tl appendClipsToMain: @[ b, c ]];

    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS([m count] == 3, "append puts all clips on main");
    PASS([m[0].uniqueID isEqual: a.uniqueID], "A comes first");
    PASS([m[1].uniqueID isEqual: b.uniqueID]
         && [m[2].uniqueID isEqual: c.uniqueID],
         "then B and C in append order");
    PASS(startsMatch(m, 0.0, 5.0, 8.0),
         "clips sit back to back with no gaps");
    PASS_NEAR([tl totalDuration], 12.0, "totalDuration covers main line");
    PASS([[tl clipWithID: [a uniqueID]] isEqual: a],
         "clipWithID finds clips");
    PASS([tl clipWithID: @"nope"] == nil,
         "clipWithID returns nil when absent");

    /* appending after the end continues from the last clip's end */
    VEClip *gapFiller = clipNamed(@"G", 1.0);
    VEClip *tail = clipNamed(@"T", 2.0);
    [tl appendClipsToMain: @[ gapFiller, tail ]];
    PASS_NEAR(gapFiller.timelineStart, 12.0,
              "multi-clip append lands back to back");
    PASS_NEAR(tail.timelineStart, 13.0, "second appended clip follows first");
  }

  /* --- ripple insert shifts later clips right --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = clipNamed(@"A", 5.0);
    VEClip *c = clipNamed(@"C", 4.0);
    [tl appendClipsToMain: @[ a, c ]];

    VEClip *x = clipNamed(@"X", 2.0);
    [tl insertClipsIntoMain: @[ x ] atTime: 5.0];

    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS([m count] == 3, "insert adds exactly one main clip");
    PASS([m[1].uniqueID isEqual: x.uniqueID], "X sits between A and C");
    PASS(startsMatch(m, 0.0, 5.0, 7.0), "C rippled right by inserted length");
    PASS_NEAR([tl totalDuration], 11.0, "total grows by inserted length");

    /* insert at time zero pushes everything */
    VEClip *y = clipNamed(@"Y", 1.5);
    [tl insertClipsIntoMain: @[ y ] atTime: 0.0];
    m = tl.mainTrack.clips;
    PASS([m[0].uniqueID isEqual: y.uniqueID], "head insert lands at zero");
    PASS(startsMatch(m, 0.0, 1.5, 6.5), "everything else shifted right");

    /* multi-clip insert ripples by combined length; t=3 falls inside A
     * (1.5..6.5) so it snaps to A's end instead of overlapping */
    VEClip *p = clipNamed(@"P", 1.0);
    VEClip *q = clipNamed(@"Q", 2.0);
    [tl insertClipsIntoMain: @[ p, q ] atTime: 3.0];
    m = tl.mainTrack.clips;
    PASS([m count] == 6, "both inserted clips present");
    PASS_NEAR(q.timelineStart - p.timelineStart, 1.0,
             "inserted pair is back to back");
    PASS_NEAR(p.timelineStart, 6.5, "pair lands after straddled clip");
    PASS_NEAR([tl totalDuration], 15.5, "total grew by pair duration");

    /* insert into empty timeline works */
    VETimeline *empty = [VETimeline new];
    VEClip *solo = clipNamed(@"S", 3.0);
    [empty insertClipsIntoMain: @[ solo ] atTime: 10.0];
    PASS_NEAR(solo.timelineStart, 0.0,
              "inserting into empty main snaps to start");
  }

  /* --- removal closes the gap --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = clipNamed(@"A", 5.0);
    VEClip *b = clipNamed(@"B", 3.0);
    VEClip *c = clipNamed(@"C", 4.0);
    VEClip *d = clipNamed(@"D", 2.0);
    [tl appendClipsToMain: @[ a, b, c, d ]];

    BOOL ok = [tl removeClipsClosingGap: @[ [b uniqueID], [c uniqueID] ]];
    PASS(ok == YES, "removing existing clips reports success");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS([m count] == 2, "only A and D remain");
    PASS([m[0].uniqueID isEqual: a.uniqueID]
         && [m[1].uniqueID isEqual: d.uniqueID],
         "right survivors kept");
    PASS_NEAR(d.timelineStart, 5.0, "D slid left to close the gap");
    PASS_NEAR([tl totalDuration], 7.0, "duration shrank with the edit");

    PASS([tl removeClipsClosingGap: @[ @"missing-id" ]] == NO,
         "removing unknown id fails cleanly");
    PASS([m count] == 2, "failed removal changed nothing");

    /* removing everything empties main */
    NSArray *restIDs = @[ a.uniqueID, d.uniqueID ];
    PASS([tl removeClipsClosingGap: restIDs] == YES,
         "removing the rest succeeds");
    PASS([tl.mainTrack.clips count] == 0, "main can become empty");
    PASS_NEAR([tl totalDuration], 0.0, "empty timeline has zero duration");
  }

  /* --- removal refuses non-main tracks --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *music = clipNamed(@"M", 30.0);
    music.timelineStart = 0.0;
    [trackOf(tl, VETrackKindMusic) addClip: music];
    PASS([tl removeClipsClosingGap: @[ [music uniqueID] ]] == NO,
         "gap-closing removal refuses clips outside main storyline");
    PASS([[tl clipWithID: [music uniqueID]] isEqual: music],
         "refused removal left the music clip alone");
  }

  /* --- split respects speed mapping --- */
  {
    /* plain 1x split */
    VETimeline *tl = [VETimeline new];
    VEClip *a = clipNamed(@"A", 10.0);
    [tl appendClipsToMain: @[ a ]];
    NSString *rightID = [tl splitClipWithID: [a uniqueID] atTime: 4.0];
    PASS(rightID != nil, "split returns the new right-hand clip id");
    PASS(![rightID isEqualToString: a.uniqueID],
         "new clip gets its own id");
    NSArray<VEClip *> *m = tl.mainTrack.clips;
    PASS([m count] == 2, "split leaves two clips on main");
    PASS_NEAR(a.timelineEnd, 4.0, "left half ends at split point");
    PASS_NEAR(a.sourceOut, 4.0, "left source out moved to split point");
    VEClip *r = [tl clipWithID: rightID];
    PASS(r != nil, "new clip reachable via clipWithID");
    PASS_NEAR(r.timelineStart, 4.0, "right half starts at split point");
    PASS_NEAR(r.sourceIn, 4.0,
              "right source in continues where left ends");
    PASS_NEAR([r timelineDuration], 6.0, "right keeps remaining duration");
    PASS_NEAR([tl totalDuration], 10.0, "split preserves total duration");

    /* 2x speed: timeline time maps to doubled source time */
    VETimeline *fast = [VETimeline new];
    VEClip *f = clipNamed(@"F", 10.0);
    f.speed = 2.0;   /* 10 source seconds play as 5 timeline seconds */
    [fast appendClipsToMain: @[ f ]];
    NSString *rid = [fast splitClipWithID: [f uniqueID] atTime: 2.0];
    PASS(rid != nil, "splitting a sped-up clip works");
    VEClip *fr = [fast clipWithID: rid];
    PASS_NEAR(f.sourceOut, 4.0,
              "timeline t=2 maps to source t=4 at 2x speed");
    PASS_NEAR(fr.sourceIn, 4.0,
              "right half resumes at mapped source time");
    PASS_NEAR(fr.speed, 2.0, "speed carries over to the right half");
    PASS_NEAR([fr timelineDuration], 3.0,
              "remaining source plays compressed by same speed");
    PASS_NEAR([fast totalDuration], 5.0,
              "total unchanged by sped-up split");
  }

  /* --- split rejects invalid cut points --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = clipNamed(@"A", 10.0);
    [tl appendClipsToMain: @[ a ]];
    PASS([tl splitClipWithID: [a uniqueID] atTime: 0.0] == nil,
         "cannot split exactly at clip start");
    PASS([tl splitClipWithID: [a uniqueID] atTime: 10.0] == nil,
         "cannot split exactly at clip end");
    PASS([tl splitClipWithID: [a uniqueID] atTime: 99.0] == nil,
         "cannot split beyond the clip");
    PASS([tl splitClipWithID: @"missing" atTime: 5.0] == nil,
         "unknown id cannot be split");
    PASS([tl.mainTrack.clips count] == 1,
         "rejected splits leave the timeline untouched");

    VEClip *thin = clipNamed(@"Thin", 0.2);
    [tl appendClipsToMain: @[ thin ]];
    PASS([tl splitClipWithID: [thin uniqueID] atTime: 10.05] == nil,
         "split point inside epsilon of an edge is rejected");
  }

  /* --- free positioning on secondary tracks --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = clipNamed(@"A", 5.0);
    [tl appendClipsToMain: @[ a ]];

    VEClip *o = clipNamed(@"O", 4.0);
    o.timelineStart = 1.0;
    [trackOf(tl, VETrackKindOverlay) addClip: o];

    VEClip *mu = clipNamed(@"Mu", 20.0);
    mu.timelineStart = 0.0;
    [trackOf(tl, VETrackKindMusic) addClip: mu];

    PASS([tl moveClipWithID: [o uniqueID] toTime: 9.0
                    inTrack: VETrackKindOverlay] == YES,
         "overlay clip moves freely");
    PASS_NEAR(o.timelineStart, 9.0, "move updates the start time");

    PASS([tl moveClipWithID: [mu uniqueID] toTime: 15.0
                    inTrack: VETrackKindMusic] == YES,
         "music clip moves freely");

    /* moving across tracks re-homes the clip */
    PASS([tl moveClipWithID: [o uniqueID] toTime: 2.0
                    inTrack: VETrackKindTitles] == YES,
         "clip can hop between secondary tracks");
    PASS([trackOf(tl, VETrackKindOverlay).clips count] == 0,
         "source track no longer holds the moved clip");
    PASS([[tl clipWithID: [o uniqueID]] isEqual: o],
         "moved clip still findable");
    PASS_NEAR(o.timelineStart, 2.0, "cross-track move applied new time");

    PASS([tl moveClipWithID: [a uniqueID] toTime: 3.0
                    inTrack: VETrackKindMain] == NO,
         "free positioning refuses the primary storyline track");
    PASS_NEAR(a.timelineStart, 0.0, "refused main move changed nothing");
    PASS([tl moveClipWithID: @"missing" toTime: 1.0
                    inTrack: VETrackKindMusic] == NO,
         "moving unknown clip fails cleanly");
  }

  /* --- time range queries --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = clipNamed(@"A", 5.0);          /* 0..5  main   */
    VEClip *b = clipNamed(@"B", 3.0);          /* 5..8  main   */
    [tl appendClipsToMain: @[ a, b ]];
    VEClip *o = clipNamed(@"O", 2.0);          /* 2..4  overlay */
    o.timelineStart = 2.0;
    [trackOf(tl, VETrackKindOverlay) addClip: o];
    VEClip *mu = clipNamed(@"Mu", 3.0);        /* 6..9  music  */
    mu.timelineStart = 6.0;
    [trackOf(tl, VETrackKindMusic) addClip: mu];

    VETimeRange *mid = [VETimeRange rangeWithStartTime: 4.0 duration: 3.0];
    NSArray *acrossAll = [tl clipsInTimeRange: mid acrossTracks: YES];
    PASS([acrossAll count] == 3,
         "range 4..7 touches A, B and music but not overlay");
    PASS([acrossAll containsObject: a] && [acrossAll containsObject: b]
         && [acrossAll containsObject: mu],
         "the right three clips come back");

    NSArray *mainOnly = [tl clipsInTimeRange: mid acrossTracks: NO];
    PASS([mainOnly count] == 2, "restricted query stays on main");
    PASS([mainOnly containsObject: a] && [mainOnly containsObject: b],
         "restricted query still finds both main clips");
    PASS([mainOnly containsObject: o] == NO,
         "overlay excluded from restricted query");

    /* boundary semantics: touching exactly the end edge excludes */
    VETimeRange *edge =
      [VETimeRange rangeWithStartTime: 8.0 duration: 1.0];
    NSArray *edgeHits = [tl clipsInTimeRange: edge acrossTracks: YES];
    PASS([edgeHits count] == 1 && [edgeHits containsObject: mu],
         "half-open ranges exclude clips ending exactly at start");

    VETimeRange *none =
      [VETimeRange rangeWithStartTime: 100.0 duration: 5.0];
    PASS([[tl clipsInTimeRange: none acrossTracks: YES] count] == 0,
         "distant range matches nothing");

    /* per-track query mirrors the timeline-level one */
    NSArray *trackHits =
      [tl.mainTrack clipsInTimeRange:
          [VETimeRange rangeWithStartTime: 0.0 duration: 4.5]];
    PASS([trackHits count] == 1 && [trackHits containsObject: a],
         "per-track range query works");
  }

  /* --- timeline serialization round trip --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *a = clipNamed(@"A", 5.0);
    VEClip *t = [VEClip titleClipWithText: @"Hi" durationSeconds: 2.0];
    t.timelineStart = 1.0;
    [tl appendClipsToMain: @[ a ]];
    [trackOf(tl, VETrackKindTitles) addClip: t];

    NSDictionary *ser = [tl serializedRepresentation];
    VETimeline *back =
      [VETimeline timelineWithSerializedRepresentation: ser];
    PASS([back.tracks count] == 4, "round trip restores all four tracks");
    PASS([back.mainTrack.clips count] == 1, "main clips restored");
    PASS([trackOf(back, VETrackKindTitles).clips count] == 1,
         "title clips restored on their own track");
    PASS([[[back clipWithID: [a uniqueID]] uniqueID]
          isEqual: a.uniqueID],
         "clip ids survive timeline round trip");
    PASS_NEAR([back totalDuration], 5.0, "duration survives round trip");
  }

  [arp release];
  return 0;
}
