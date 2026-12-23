/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VETimeline multi-track features (SPEC 11):
 * trackIndex, isOverlayTrack, mediaType, addTrackOfKind:mediaType:,
 * VEAddTrackCommand, and serialization of track properties. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "../../Model/VEClip.h"
#import "../../Model/VETimeRange.h"
#import "../../Commands/VEEditingCommands.h"

static VEClip *clipNamed(NSString *name, double duration)
{
  VEClip *c = [VEClip new];
  c.assetID = [NSString stringWithFormat: @"asset-%@", name];
  c.sourceIn = 0.0;
  c.sourceOut = duration;
  return c;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- VETrack properties --- */
  {
    VETrack *track = [[VETrack alloc] init];
    PASS(track.trackIndex == -1, "new track has trackIndex -1");
    PASS(track.isOverlayTrack == NO, "new track is not overlay by default");
    PASS(track.mediaType == VETrackMediaTypeVideo, "new track is video by default");

    track.kind = VETrackKindOverlay;
    PASS(track.isOverlayTrack == YES, "overlay kind makes isOverlayTrack YES");

    track.kind = VETrackKindMain;
    PASS(track.isOverlayTrack == NO, "main kind makes isOverlayTrack NO");

    track.kind = VETrackKindMusic;
    PASS(track.mediaType == VETrackMediaTypeVideo, "music kind keeps video mediaType");
    track.mediaType = VETrackMediaTypeAudio;
    PASS(track.mediaType == VETrackMediaTypeAudio, "can set music track to audio mediaType");

    [track release];
  }

  /* --- VETimeline default tracks have correct indices --- */
  {
    VETimeline *tl = [VETimeline new];
    PASS([tl.tracks count] == 4, "timeline starts with four tracks");

    PASS([tl.tracks[0] trackIndex] == 0, "overlay track has index 0");
    PASS([tl.tracks[1] trackIndex] == 1, "main track has index 1");
    PASS([tl.tracks[2] trackIndex] == 2, "music track has index 2");
    PASS([tl.tracks[3] trackIndex] == 3, "titles track has index 3");

    PASS([tl.tracks[0] isOverlayTrack] == YES, "track 0 is overlay");
    PASS([tl.tracks[1] isOverlayTrack] == NO, "track 1 is not overlay");
    PASS([tl.tracks[2] isOverlayTrack] == NO, "track 2 is not overlay");
    PASS([tl.tracks[3] isOverlayTrack] == NO, "track 3 is not overlay");

    PASS([tl.tracks[0] mediaType] == VETrackMediaTypeVideo, "overlay is video");
    PASS([tl.tracks[1] mediaType] == VETrackMediaTypeVideo, "main is video");
    PASS([tl.tracks[2] mediaType] == VETrackMediaTypeAudio, "music is audio");
    PASS([tl.tracks[3] mediaType] == VETrackMediaTypeVideo, "titles is video");

    [tl release];
  }

  /* --- addTrackOfKind:mediaType: --- */
  {
    VETimeline *tl = [VETimeline new];
    NSInteger initialCount = (NSInteger)[tl.tracks count];

    VETrack *newOverlay = [tl addTrackOfKind: VETrackKindOverlay mediaType: VETrackMediaTypeVideo];
    PASS([tl.tracks count] == initialCount + 1, "addTrack increases track count");
    PASS(newOverlay.kind == VETrackKindOverlay, "new track has correct kind");
    PASS(newOverlay.mediaType == VETrackMediaTypeVideo, "new track has correct mediaType");
    PASS(newOverlay.trackIndex == initialCount, "new track gets next index");

    VETrack *newAudio = [tl addTrackOfKind: VETrackKindMusic mediaType: VETrackMediaTypeAudio];
    PASS([tl.tracks count] == initialCount + 2, "second addTrack increases count again");
    PASS(newAudio.kind == VETrackKindMusic, "second track has correct kind");
    PASS(newAudio.mediaType == VETrackMediaTypeAudio, "second track is audio");

    [tl release];
  }

  /* --- clips on dynamically added tracks --- */
  {
    VETimeline *tl = [VETimeline new];
    VETrack *extraTrack = [tl addTrackOfKind: VETrackKindOverlay mediaType: VETrackMediaTypeVideo];

    VEClip *clip = clipNamed(@"X", 3.0);
    clip.timelineStart = 1.0;
    [extraTrack addClip: clip];

    PASS([extraTrack.clips count] == 1, "clip added to extra track");
    PASS([[tl clipWithID: clip.uniqueID] isEqual: clip], "clip findable via clipWithID");

    [tl release];
  }

  /* --- VEAddTrackCommand --- */
  {
    VETimeline *tl = [VETimeline new];
    NSInteger before = (NSInteger)[tl.tracks count];

    VEAddTrackCommand *cmd = [[VEAddTrackCommand alloc] initWithTimeline: tl
                                                                    kind: VETrackKindOverlay
                                                               mediaType: VETrackMediaTypeVideo];
    PASS([cmd isValid] == YES, "AddTrackCommand is valid");
    PASS([cmd execute] == YES, "AddTrackCommand executes successfully");
    PASS([tl.tracks count] == before + 1, "track was added after command execute");

    [cmd undo];
    PASS([tl.tracks count] == before, "track was removed after command undo");

    [cmd release];
    [tl release];
  }

  /* --- redo brings back the very same track, so commands recorded after
   * the add can still find it by identity --- */
  {
    VETimeline *tl = [VETimeline new];
    VEAddTrackCommand *cmd = [[VEAddTrackCommand alloc] initWithTimeline: tl
                                                                    kind: VETrackKindOverlay
                                                               mediaType: VETrackMediaTypeVideo];
    [cmd execute];
    NSString *addedID = [[[tl.tracks lastObject] uniqueID] copy];
    [cmd undo];
    [cmd execute];
    PASS([tl trackWithID: addedID] != nil,
         "redo restores the track under its original identity");
    [addedID release];
    [cmd release];
    [tl release];
  }

  /* --- serialization round-trip with track properties --- */
  {
    VETimeline *tl = [VETimeline new];
    VETrack *extra = [tl addTrackOfKind: VETrackKindMusic mediaType: VETrackMediaTypeAudio];
    VEClip *clip = clipNamed(@"M", 5.0);
    clip.timelineStart = 2.0;
    [extra addClip: clip];

    NSDictionary *ser = [tl serializedRepresentation];
    VETimeline *restored = [VETimeline timelineWithSerializedRepresentation: ser];

    PASS([restored.tracks count] == [tl.tracks count],
         "round trip preserves track count");

    VETrack *restoredExtra = restored.tracks[4];
    PASS(restoredExtra.kind == VETrackKindMusic,
         "restored extra track has correct kind");
    PASS(restoredExtra.mediaType == VETrackMediaTypeAudio,
         "restored extra track has correct mediaType");
    PASS(restoredExtra.trackIndex == 4,
         "restored extra track has correct index");

    [tl release];
    [restored release];
  }

  /* --- trackOfClip for overlay --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *overlayClip = clipNamed(@"O", 4.0);
    overlayClip.timelineStart = 1.0;
    [tl.tracks[0] addClip: overlayClip];

    VEClip *mainClip = clipNamed(@"M", 3.0);
    [tl.mainTrack addClip: mainClip];

    VEClip *found = [tl clipWithID: overlayClip.uniqueID];
    PASS(found != nil, "overlay clip findable");
    PASS(found.timelineStart == 1.0, "overlay clip has correct start");

    [tl release];
  }

  /* --- which track a clip sits on --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VEClip *storyline = [VEClip clipWithAssetID: @"a"];
    storyline.sourceOut = 2.0;
    [tl appendClipsToMain: @[ storyline ]];
    VEClip *music = [VEClip clipWithAssetID: @"b"];
    music.sourceOut = 2.0;
    [[tl trackForKind: VETrackKindMusic] addClip: music];

    PASS([tl trackContainingClipID: storyline.uniqueID] == tl.mainTrack,
         "a storyline clip is found on the main track");
    PASS([tl trackContainingClipID: music.uniqueID]
           == [tl trackForKind: VETrackKindMusic],
         "and a music clip on the music track");
    PASS([tl trackContainingClipID: @"nobody"] == nil,
         "a clip that is on no track has no track");
    [storyline release];
    [music release];
  }

  /* --- what a track does to its sound --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *music = [tl trackForKind: VETrackKindMusic];
    PASS(music.gain == 1.0, "a track passes its sound through as it is");
    PASS(music.pan == 0.0, "in the middle");

    music.gain = 1.5;
    music.pan = -0.5;
    NSDictionary *dict = [music serializedRepresentation];
    VETrack *back = [VETrack trackWithSerializedRepresentation: dict];
    PASS(back.gain == 1.5 && back.pan == -0.5,
         "gain and pan survive saving the project (%g, %g)",
         back.gain, back.pan);

    /* Nonsense is refused rather than kept. */
    music.gain = -1.0;
    PASS(music.gain == 1.5, "a gain below nothing is not taken (%g)",
         music.gain);
    music.pan = 4.0;
    PASS(music.pan == 1.0, "and a pan past the side stops there (%g)",
         music.pan);
  }

  /* --- a long film: clips are found without walking through them --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *music = [tl trackForKind: VETrackKindMusic];
    NSMutableArray<VEClip *> *made = [NSMutableArray array];
    for (int i = 0; i < 1000; i++)
      {
        VEClip *clip = clipNamed(@"a", 1.0);
        clip.timelineStart = i * 2.0;
        [music addClip: clip];
        [made addObject: clip];
      }
    /* Copying a thousand clips for every question was most of the time
     * the timeline took to draw: the list is the same object until the
     * track changes. */
    NSArray *once = music.clips;
    PASS(music.clips == once && [once count] == 1000,
         "a track hands out one list as long as nothing changes");
    PASS([tl clipWithID: made[700].uniqueID] == made[700]
         && [tl trackContainingClipID: made[700].uniqueID] == music
         && [music clipWithID: made[0].uniqueID] == made[0],
         "a clip is found by its identifier");
    PASS([tl clipWithID: @"none"] == nil
         && [tl trackContainingClipID: @"none"] == nil
         && [tl clipWithID: nil] == nil, "one that is not there is not");

    [music removeClip: made[700]];
    PASS(music.clips != once && [music.clips count] == 999
         && [once count] == 1000,
         "after a change the list is another, and the old one as it was");
    PASS([tl clipWithID: made[700].uniqueID] == nil,
         "a removed clip is no longer found");
    VEClip *late = clipNamed(@"b", 1.0);
    late.timelineStart = 5000.0;
    [music addClip: late];
    PASS([tl clipWithID: late.uniqueID] == late, "an added one is");

    /* Pasting gives clips new identifiers while they are on a track. */
    NSString *old = [[made[3].uniqueID copy] autorelease];
    made[3].uniqueID = @"renamed";
    PASS([tl clipWithID: @"renamed"] == made[3]
         && [tl clipWithID: old] == nil,
         "a clip that got another identifier is found by the new one "
         "only");
    /* The storyline in order, whether the track's list is or not. */
    VETimeline *film = [[VETimeline new] autorelease];
    VEClip *x = clipNamed(@"x", 2.0), *y = clipNamed(@"y", 2.0),
      *z = clipNamed(@"z", 2.0);
    [film appendClipsToMain: @[ x, y, z ]];
    PASS([film clipBefore: z] == y && [film clipBefore: x] == nil,
         "the clip before another is found on a storyline in order");
    x.timelineStart = 100.0;
    PASS([film clipBefore: x] == z && [film clipBefore: y] == nil
         && [film clipBefore: z] == y,
         "and on one whose clips were moved since they were added");

    VETrack *copy = [[music copy] autorelease];
    PASS([copy clipWithID: @"renamed"] != nil
         && [copy clipWithID: @"renamed"] != made[3]
         && [copy.clips count] == [music.clips count],
         "a copied track finds its own clips");
  }

  [arp release];
  return 0;
}
