/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for editing commands on tracks added beyond the
 * four defaults: clips must land on, leave and return to the exact track
 * they were addressed to, never just the first track of the same kind. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEEditingCommands.h"
#import "VEAddSoundCommand.h"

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

  /* --- adding clips onto an added track --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *overlay2 = [tl addTrackOfKind: VETrackKindOverlay
                                 mediaType: VETrackMediaTypeVideo];
    NSArray *clips = @[ clipOfLength(2.0) ];
    VEAddClipsCommand *cmd =
      [[[VEAddClipsCommand alloc] initWithTimeline: tl
                                             clips: clips
                                     onTrackWithID: overlay2.uniqueID
                                            atTime: 1.0] autorelease];
    PASS([cmd execute], "adding onto an added overlay succeeds");
    PASS([overlay2.clips count] == 1
         && [[tl trackForKind: VETrackKindOverlay].clips count] == 0,
         "the clip lands on the addressed track only");
    [cmd undo];
    PASS([overlay2.clips count] == 0, "undo takes it off that track again");
  }

  /* --- the storyline and unknown tracks are no free-placement targets --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    NSArray *clips = @[ clipOfLength(2.0) ];
    VEAddClipsCommand *onMain =
      [[[VEAddClipsCommand alloc] initWithTimeline: tl
                                             clips: clips
                                     onTrackWithID: tl.mainTrack.uniqueID
                                            atTime: 1.0] autorelease];
    PASS([onMain isValid] == NO, "free placement never targets the storyline");
    VEAddClipsCommand *onUnknown =
      [[[VEAddClipsCommand alloc] initWithTimeline: tl
                                             clips: clips
                                     onTrackWithID: @"no-such-track"
                                            atTime: 1.0] autorelease];
    PASS([onUnknown isValid] == NO, "an unknown track is rejected");
  }

  /* --- removing a clip from an added track and undoing --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *music2 = [tl addTrackOfKind: VETrackKindMusic
                               mediaType: VETrackMediaTypeAudio];
    VEClip *clip = clipOfLength(3.0);
    clip.timelineStart = 4.0;
    [music2 addClip: clip];
    NSArray *ids = @[ clip.uniqueID ];
    VERemoveClipsCommand *cmd =
      [[[VERemoveClipsCommand alloc] initWithTimeline: tl
                                              clipIDs: ids] autorelease];
    PASS([cmd execute], "removing from an added track succeeds");
    PASS([music2.clips count] == 0, "the clip is gone from the added track");
    [cmd undo];
    PASS([music2.clips count] == 1
         && [[tl trackForKind: VETrackKindMusic].clips count] == 0,
         "undo puts the clip back on the added track");
    VEClip *back = [music2.clips firstObject];
    PASS(back.timelineStart == 4.0, "at its original position");
  }

  /* --- moving between two tracks of the same kind --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *overlay = [tl trackForKind: VETrackKindOverlay];
    VETrack *overlay2 = [tl addTrackOfKind: VETrackKindOverlay
                                 mediaType: VETrackMediaTypeVideo];
    VEClip *clip = clipOfLength(2.0);
    clip.timelineStart = 1.0;
    [overlay addClip: clip];
    VEMoveClipCommand *cmd =
      [[[VEMoveClipCommand alloc] initWithTimeline: tl
                                            clipID: clip.uniqueID
                                     toTrackWithID: overlay2.uniqueID
                                            atTime: 5.0] autorelease];
    PASS([cmd execute], "moving onto the added overlay succeeds");
    PASS([overlay2.clips containsObject: clip] && clip.timelineStart == 5.0,
         "the clip sits on the added overlay at the new time");
    [cmd undo];
    PASS([overlay.clips containsObject: clip] && clip.timelineStart == 1.0,
         "undo returns it to the first overlay at the old time");
  }

  /* --- moving from an added track into the storyline and back --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *music2 = [tl addTrackOfKind: VETrackKindMusic
                               mediaType: VETrackMediaTypeAudio];
    VEClip *clip = clipOfLength(2.0);
    clip.timelineStart = 3.0;
    [music2 addClip: clip];
    VEMoveClipCommand *cmd =
      [[[VEMoveClipCommand alloc] initWithTimeline: tl
                                            clipID: clip.uniqueID
                                     toTrackWithID: tl.mainTrack.uniqueID
                                            atTime: 0.0] autorelease];
    PASS([cmd execute], "moving into the storyline succeeds");
    PASS([tl.mainTrack.clips containsObject: clip], "the clip joined the storyline");
    [cmd undo];
    PASS([music2.clips containsObject: clip] && clip.timelineStart == 3.0,
         "undo returns it to the added music track");
  }

  /* --- unknown destination --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VEClip *clip = clipOfLength(2.0);
    [[tl trackForKind: VETrackKindOverlay] addClip: clip];
    VEMoveClipCommand *cmd =
      [[[VEMoveClipCommand alloc] initWithTimeline: tl
                                            clipID: clip.uniqueID
                                     toTrackWithID: @"no-such-track"
                                            atTime: 1.0] autorelease];
    PASS([cmd isValid] == NO, "a move onto an unknown track is invalid");
  }

  /* --- removing a track takes its clips along; undo brings both back
   * at the same position --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VETrack *overlay2 = [tl addTrackOfKind: VETrackKindOverlay
                                 mediaType: VETrackMediaTypeVideo];
    VEClip *clip = clipOfLength(2.0);
    clip.timelineStart = 1.0;
    [overlay2 addClip: clip];
    NSString *clipID = [[clip.uniqueID copy] autorelease];
    NSString *trackID = [[overlay2.uniqueID copy] autorelease];
    NSUInteger index = [tl.tracks indexOfObjectIdenticalTo: overlay2];
    NSArray *orderBefore = [tl tracksInDisplayOrder];

    VERemoveTrackCommand *cmd =
      [[[VERemoveTrackCommand alloc] initWithTimeline: tl
                                              trackID: trackID] autorelease];
    PASS([cmd isValid], "removing an added track is valid");
    PASS([cmd execute], "removing an added track succeeds");
    PASS([tl trackWithID: trackID] == nil && [tl clipWithID: clipID] == nil,
         "the track and its clips are gone");

    [cmd undo];
    VETrack *back = [tl trackWithID: trackID];
    PASS(back != nil && [tl.tracks indexOfObjectIdenticalTo: back] == index,
         "undo puts the track back at its old position");
    PASS([tl clipWithID: clipID] != nil, "undo brings its clips back");
    PASS([[tl tracksInDisplayOrder] isEqual: orderBefore],
         "the rows are in the same order again");

    [cmd redo];
    PASS([tl trackWithID: trackID] == nil, "redo removes the track again");
  }

  /* --- tracks editing depends on cannot be removed --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VERemoveTrackCommand *storyline =
      [[[VERemoveTrackCommand alloc] initWithTimeline: tl
                                              trackID: tl.mainTrack.uniqueID] autorelease];
    PASS([storyline isValid] == NO, "the storyline cannot be removed");
    VETrack *music = [tl trackForKind: VETrackKindMusic];
    VERemoveTrackCommand *lastMusic =
      [[[VERemoveTrackCommand alloc] initWithTimeline: tl
                                              trackID: music.uniqueID] autorelease];
    PASS([lastMusic isValid] == NO, "the last music track cannot be removed");
  }

  /* --- a title or sound that is added, moves with a later edit, and is
   * undone and redone together with it, is where it was --- */
  {
    VETimeline *tl = [[VETimeline new] autorelease];
    VEClip *first = clipOfLength(2.0), *second = clipOfLength(4.0);
    [[[[VEAddClipsCommand alloc] initWithTimeline: tl
                                            clips: @[ first, second ]]
      autorelease] execute];
    VEClip *sound = clipOfLength(1.0);
    VEAddSoundCommand *add =
      [[[VEAddSoundCommand alloc] initWithTimeline: tl
                                             clips: @[ sound ]
                                  preferredTrackID: nil
                                            atTime: 3.0
                                              name: @"Add"] autorelease];
    PASS([add execute], "a sound is added over the second clip");
    VERippleDeleteCommand *cut =
      [[[VERippleDeleteCommand alloc] initWithTimeline: tl
        clipID: [[tl mainTrack].clips[0] uniqueID]] autorelease];
    PASS([cut execute]
         && fabs([tl clipWithID: sound.uniqueID].timelineStart - 1.0) < 1e-6,
         "it moves along when the first clip is cut out");
    [cut undo];
    [add undo];
    PASS([tl clipWithID: sound.uniqueID] == nil, "undo takes it away");
    [add redo];
    PASS(fabs([tl clipWithID: sound.uniqueID].timelineStart - 3.0) < 1e-6,
         "redo puts it back over the second clip");
    [cut redo];
    PASS(fabs([tl clipWithID: sound.uniqueID].timelineStart - 1.0) < 1e-6,
         "redoing the cut moves it along again (%g)",
         [tl clipWithID: sound.uniqueID].timelineStart);
  }

  [arp release];
  return 0;
}
