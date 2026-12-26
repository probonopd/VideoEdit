/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for tracks added beyond the four defaults
 * (SPEC 11): stable track identity, display order, names, moves onto a
 * specific track, and that saving and loading keeps every track. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectTemplate.h"

static VEClip *clipOfLength(double duration)
{
  VEClip *c = [VEClip new];
  c.assetID = @"asset";
  c.sourceIn = 0.0;
  c.sourceOut = duration;
  return [c autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- every track has its own identity --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *extra = [tl addTrackOfKind: VETrackKindOverlay
                              mediaType: VETrackMediaTypeVideo];
    NSMutableSet *ids = [NSMutableSet set];
    for (VETrack *t in tl.tracks)
      if ([t.uniqueID length] > 0)
        [ids addObject: t.uniqueID];
    PASS([ids count] == [tl.tracks count], "every track has a distinct uniqueID");
    PASS([tl trackWithID: extra.uniqueID] == extra, "trackWithID finds an added track");
    PASS([tl trackWithID: @"no-such-track"] == nil, "trackWithID returns nil for unknown IDs");
    PASS([tl trackWithID: nil] == nil, "trackWithID returns nil for nil");
  }

  /* --- copies keep track identity so commands can still resolve them --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *extra = [tl addTrackOfKind: VETrackKindMusic
                              mediaType: VETrackMediaTypeAudio];
    VETimeline *copy = [[tl copy] autorelease];
    VETrack *copied = [copy trackWithID: extra.uniqueID];
    PASS(copied != nil && copied != extra, "a timeline copy has a distinct track with the same uniqueID");
  }

  /* --- display order: rows stack like the layers of the picture --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *overlay = [tl trackForKind: VETrackKindOverlay];
    VETrack *main = [tl trackForKind: VETrackKindMain];
    VETrack *music = [tl trackForKind: VETrackKindMusic];
    VETrack *titles = [tl trackForKind: VETrackKindTitles];

    NSArray *defaults = @[ titles, overlay, main, music ];
    PASS([[tl tracksInDisplayOrder] isEqual: defaults], "default display order is titles, overlay, main, music");

    VETrack *overlay2 = [tl addTrackOfKind: VETrackKindOverlay
                                 mediaType: VETrackMediaTypeVideo];
    VETrack *music2 = [tl addTrackOfKind: VETrackKindMusic
                               mediaType: VETrackMediaTypeAudio];
    VETrack *titles2 = [tl addTrackOfKind: VETrackKindTitles
                                mediaType: VETrackMediaTypeVideo];
    NSArray *expected = @[ titles2, titles, overlay2, overlay, main, music,
                           music2 ];
    PASS([[tl tracksInDisplayOrder] isEqual: expected],
         "added titles and overlays go on top, added music below the first");
  }

  /* --- names users can tell rows apart by --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *overlay2 = [tl addTrackOfKind: VETrackKindOverlay
                                 mediaType: VETrackMediaTypeVideo];
    VETrack *music2 = [tl addTrackOfKind: VETrackKindMusic
                               mediaType: VETrackMediaTypeAudio];
    PASS_EQUAL([tl nameForTrack: tl.mainTrack], @"V1", "the storyline is V1");
    PASS_EQUAL([tl nameForTrack: [tl trackForKind: VETrackKindOverlay]], @"V2", "the first overlay is V2");
    PASS_EQUAL([tl nameForTrack: overlay2], @"V3", "an added overlay is V3");
    PASS_EQUAL([tl nameForTrack: [tl trackForKind: VETrackKindMusic]], @"A1", "the first music track is A1");
    PASS_EQUAL([tl nameForTrack: music2], @"A2", "an added music track is A2");
    PASS_EQUAL([tl nameForTrack: [tl trackForKind: VETrackKindTitles]], @"T1", "the titles track is T1");
  }

  /* --- moving a clip onto one specific track of a kind --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *overlay = [tl trackForKind: VETrackKindOverlay];
    VETrack *overlay2 = [tl addTrackOfKind: VETrackKindOverlay
                                 mediaType: VETrackMediaTypeVideo];
    VEClip *clip = clipOfLength(2.0);
    clip.timelineStart = 1.0;
    [overlay addClip: clip];

    PASS([tl moveClipWithID: clip.uniqueID toTime: 3.0 toTrack: overlay2],
         "moving a clip onto the added overlay succeeds");
    PASS([overlay2.clips containsObject: clip] && [overlay.clips count] == 0,
         "the clip now lives on the added overlay only");
    PASS(clip.timelineStart == 3.0, "the moved clip starts at the new time");
    PASS([tl moveClipWithID: clip.uniqueID toTime: 0.0 toTrack: tl.mainTrack] == NO,
         "free moves never target the magnetic storyline");
  }

  /* --- re-adding the same track object keeps redo stable --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *extra = [tl addTrackOfKind: VETrackKindOverlay
                              mediaType: VETrackMediaTypeVideo];
    NSString *extraID = [[extra.uniqueID copy] autorelease];
    [extra retain];
    [tl removeTrack: extra];
    PASS([tl trackWithID: extraID] == nil, "a removed track is gone");
    [tl addTrack: extra];
    PASS([tl trackWithID: extraID] == extra, "addTrack puts the very same track back");
    [extra release];
  }

  /* --- removing a track keeps trackIndex equal to the array position --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *a = [tl addTrackOfKind: VETrackKindOverlay
                          mediaType: VETrackMediaTypeVideo];
    VETrack *b = [tl addTrackOfKind: VETrackKindMusic
                          mediaType: VETrackMediaTypeAudio];
    [tl removeTrack: a];
    PASS(b.trackIndex == (NSInteger)[tl.tracks indexOfObjectIdenticalTo: b],
         "trackIndex follows the array position after a removal");
  }

  /* --- saving and loading keeps every track --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *music2 = [tl addTrackOfKind: VETrackKindMusic
                               mediaType: VETrackMediaTypeAudio];
    music2.muted = YES;
    music2.height = 80.0;
    VEClip *clip = clipOfLength(4.0);
    clip.timelineStart = 2.0;
    [music2 addClip: clip];
    [tl trackForKind: VETrackKindOverlay].soloed = YES;

    VETimeline *restored =
      [VETimeline timelineWithSerializedRepresentation: [tl serializedRepresentation]];
    VETrack *restoredMusic2 = [restored trackWithID: music2.uniqueID];

    PASS([restored.tracks count] == [tl.tracks count], "loading keeps the added track");
    PASS(restoredMusic2 != nil && restoredMusic2.kind == VETrackKindMusic,
         "the added track comes back under its own identity");
    PASS([restoredMusic2.clips count] == 1
         && [[restored trackForKind: VETrackKindMusic].clips count] == 0,
         "clips of the added track are not merged into the first music track");
    PASS(restoredMusic2.muted == YES && restoredMusic2.height == 80.0,
         "mute state and height survive loading");
    PASS([restored trackForKind: VETrackKindOverlay].soloed == YES,
         "solo state of a default track survives loading");
  }

  /* --- projects saved before tracks had identities --- */
  {
    NSDictionary *legacyMain = @{ @"kind": @(VETrackKindMain), @"clips": @[] };
    NSDictionary *legacy = @{ @"tracks": @[ legacyMain ] };
    VETimeline *restored = [VETimeline timelineWithSerializedRepresentation: legacy];
    NSMutableSet *ids = [NSMutableSet set];
    for (VETrack *t in restored.tracks)
      if ([t.uniqueID length] > 0)
        [ids addObject: t.uniqueID];
    PASS([restored.tracks count] == 4, "an old project still gets all four default tracks");
    PASS([ids count] == 4, "tracks from an old project get distinct identities");
  }

  /* --- templates describe the initial tracks rather than tracks on top
   * of the four defaults, so no template yields a second storyline --- */
  {
    const VETrackKind kinds[] = {
      VETrackKindOverlay, VETrackKindMain, VETrackKindMusic, VETrackKindTitles
    };
    for (VEProjectTemplate *tmpl in [VEProjectTemplate builtInTemplates])
      {
        VEProject *project = [[tmpl newProject] autorelease];
        BOOL matches = YES;
        for (NSUInteger k = 0; k < sizeof(kinds) / sizeof(kinds[0]); k++)
          {
            NSUInteger wanted = 0;
            for (VETemplateTrack *tt in tmpl.tracks)
              if (tt.kind == kinds[k])
                wanted++;
            NSUInteger have = 0;
            for (VETrack *t in project.timeline.tracks)
              if (t.kind == kinds[k])
                have++;
            if (have != MAX(wanted, (NSUInteger) 1))
              matches = NO;
          }
        PASS(matches, "template %s creates one row per template track",
             [tmpl.name UTF8String]);
      }
  }

  /* --- which tracks may be removed: never the storyline and never the
   * last track of a kind, because editing relies on one of each --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *overlay = [tl trackForKind: VETrackKindOverlay];
    VETrack *stranger = [[VETrack new] autorelease];
    PASS([tl canRemoveTrack: tl.mainTrack] == NO, "the storyline cannot be removed");
    PASS([tl canRemoveTrack: overlay] == NO, "the only overlay cannot be removed");
    PASS([tl canRemoveTrack: stranger] == NO, "a foreign track cannot be removed");
    VETrack *overlay2 = [tl addTrackOfKind: VETrackKindOverlay
                                 mediaType: VETrackMediaTypeVideo];
    PASS([tl canRemoveTrack: overlay2] && [tl canRemoveTrack: overlay],
         "either of two overlays can be removed");
  }

  /* --- putting a track back where it was --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *extra = [[VETrack new] autorelease];
    extra.kind = VETrackKindMusic;
    [tl insertTrack: extra atIndex: 1];
    PASS([tl.tracks indexOfObjectIdenticalTo: extra] == 1 && extra.trackIndex == 1,
         "insertTrack:atIndex: places the track at that position");
    PASS([tl.tracks[2] trackIndex] == 2, "later tracks are renumbered");
  }

  [arp release];
  return 0;
}
