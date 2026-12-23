/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VEAddTransitionCommand,
 * VERemoveTransitionCommand and VETimelinePasteboard (SPEC 12/14/16):
 * attach/remove transitions on clip edges with exact undo, plus
 * copy/paste of independent deep clip copies through the shared
 * pasteboard. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEEffect.h"
#import "VETransitionModel.h"
#import "VEKeyframes.h"
#import "VEEditingCommands.h"
#import "VETimelinePasteboard.h"
#include <unistd.h>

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

static VETimeline *TimelineWithMainClips(void)
{
  VETimeline *tl = [VETimeline new];
  [tl appendClipsToMain:@[ AssetClip(@"A", 5.0), AssetClip(@"B", 4.0) ]];
  return tl;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [VETimelinePasteboard setPasteboardName:
    [NSString stringWithFormat: @"VideoEditTest%d", getpid()]];

  /* --- add transition on the incoming edge --- */
  {
    VETimeline *tl = TimelineWithMainClips();
    VEClip *b = tl.mainTrack.clips[1];
    PASS(b.transitionIn == nil, "fresh clip has no incoming transition");

    VEAddTransitionCommand *cmd =
      [[VEAddTransitionCommand alloc] initWithTimeline:tl
                                                clipID:b.uniqueID
                                                  edge:VETransitionEdgeIn
                                        transitionType:VETransitionDissolve
                                       durationSeconds:0.5];
    PASS([cmd execute] == YES, "transition add executes");
    /* On the storyline the boundary into B belongs to A's outgoing slot. */
    VETransitionModel *into = [tl transitionBeforeClip:b];
    PASS(into != nil && b.transitionIn == nil,
         "the boundary into the clip holds the transition");
    PASS([into.transitionID isEqual:VETransitionDissolve],
         "dissolve attached");
    PASS_NEAR(into.durationSeconds, 0.5, "duration kept");

    [cmd undo];
    PASS([tl transitionBeforeClip:b] == nil, "undo detaches the transition");
    [cmd redo];
    into = [tl transitionBeforeClip:b];
    PASS(into != nil && EQ(into.durationSeconds, 0.5),
         "redo reattaches with same settings");
  }

  /* --- outgoing edge and replacement semantics --- */
  {
    VETimeline *tl = TimelineWithMainClips();
    VEClip *a = tl.mainTrack.clips[0];

    VEAddTransitionCommand *outCmd =
      [[VEAddTransitionCommand alloc] initWithTimeline:tl
                                                clipID:a.uniqueID
                                                  edge:VETransitionEdgeOut
                                        transitionType:VETransitionFadeToBlack
                                       durationSeconds:0.3];
    PASS([outCmd execute] == YES, "outgoing transition attaches");
    PASS(a.transitionOut != nil && a.transitionIn == nil,
         "only the outgoing slot touched");

    NSDictionary *firstOut =
      [a.transitionOut serializedRepresentation];

    VEAddTransitionCommand *replace =
      [[VEAddTransitionCommand alloc] initWithTimeline:tl
                                                clipID:a.uniqueID
                                                  edge:VETransitionEdgeOut
                                        transitionType:VETransitionWipeLeft
                                       durationSeconds:0.9];
    PASS([replace execute] == YES, "replacing add succeeds");
    PASS([a.transitionOut.transitionID isEqual:VETransitionWipeLeft],
         "new transition occupies the slot");

    [replace undo];
    PASS_EQUAL([a.transitionOut serializedRepresentation], firstOut,
               "undo brings back the previous transition exactly");
  }

  /* --- remove transition and restore it --- */
  {
    VETimeline *tl = TimelineWithMainClips();
    VEClip *a = tl.mainTrack.clips[0];
    a.transitionOut =
      [VETransitionModel transitionWithID:VETransitionFadeFromWhite
                           durationSeconds:0.7];
    NSDictionary *stored =
      [a.transitionOut serializedRepresentation];

    VERemoveTransitionCommand *cmd =
      [[VERemoveTransitionCommand alloc] initWithTimeline:tl
                                                   clipID:a.uniqueID
                                                     edge:VETransitionEdgeOut];
    PASS(cmd.isValid == YES, "remove validates when a transition exists");
    PASS([cmd execute] == YES, "remove executes");
    PASS(a.transitionOut == nil, "slot cleared");

    [cmd undo];
    PASS(a.transitionOut != nil, "undo reattaches a transition object");
    PASS_EQUAL([a.transitionOut serializedRepresentation], stored,
               "reattached transition identical to the original");
    [cmd redo];
    PASS(a.transitionOut == nil, "redo clears the slot again");

    VERemoveTransitionCommand *empty =
      [[VERemoveTransitionCommand alloc]
        initWithTimeline:tl
                  clipID:a.uniqueID
                    edge:VETransitionEdgeIn];
    PASS(empty.isValid == NO,
         "removing from an empty slot fails validation");
  }

  /* --- transitions on unknown clips are refused --- */
  {
    VETimeline *tl = TimelineWithMainClips();
    VEAddTransitionCommand *missing =
      [[VEAddTransitionCommand alloc] initWithTimeline:tl
                                                clipID:@"ghost"
                                                  edge:VETransitionEdgeIn
                                        transitionType:VETransitionCut
                                       durationSeconds:0.2];
    PASS(missing.isValid == NO || [missing execute] == NO,
         "add on missing clip refused");
  }

  /* --- pasteboard round trip yields independent deep copies --- */
  {
    NSPasteboard *pb = [VETimelinePasteboard pasteboard];
    [pb declareTypes:@[] owner:nil];

    PASS([[VETimelinePasteboard clipsFromPasteboard] count] == 0,
         "no clips available before anything was copied");

    VEClip *rich = AssetClip(@"Rich", 6.0);
    rich.volume = 0.7;
    [rich.effects addObject:[VEEffect effectWithID:@"blur"
                                             params:@{ @"radius": @3 }]];
    [rich.volumeKeyframes setValue:0.3 atTime:1.0];
    rich.transitionIn =
      [VETransitionModel transitionWithID:VETransitionFadeFromBlack
                           durationSeconds:0.4];

    VEClip *title = [VEClip titleClipWithText:@"Card"
                              durationSeconds:2.0];

    [VETimelinePasteboard copyClips:@[ rich, title ]];

    NSArray<VEClip *> *copies = [VETimelinePasteboard clipsFromPasteboard];
    PASS([copies count] == 2, "both clips come back off the pasteboard");

    VEClip *copyRich = copies[0];
    PASS(copyRich != rich, "pasteboard hands out fresh instances");
    PASS(copyRich.titlePayload == nil,
         "asset clip stays an asset clip through the trip");
    PASS_NEAR(copyRich.volume, 0.7, "volume survives serialization");
    PASS_NEAR(
      [copyRich.volumeKeyframes valueAtTime:1.0], 0.3,
      "keyframes survive serialization");
    PASS([copyRich.transitionIn.transitionID
             isEqual:VETransitionFadeFromBlack],
         "transitions survive serialization");
    PASS(![copyRich.uniqueID isEqualToString: rich.uniqueID],
         "the copy has an ID of its own, or changing it would change the"
         " original");
    NSMutableDictionary *copied =
      [[[copyRich serializedRepresentation] mutableCopy] autorelease];
    copied[@"unique-id"] = rich.uniqueID;
    PASS_EQUAL(copied, [rich serializedRepresentation],
               "copied state equals original state in all else");

    copyRich.volume = 0.1;
    NSArray<VEClip *> *again = [VETimelinePasteboard clipsFromPasteboard];
    PASS_NEAR(again[0].volume, 0.7,
              "mutating one paste does not poison the next read");
    PASS_NEAR(rich.volume, 0.7,
              "original unaffected by mutations of its copy");

    VEClip *copyTitle = copies[1];
    PASS([copyTitle isTitleClip], "title clip keeps its identity");
    PASS([copyTitle.titlePayload[VETitleTextKey] isEqual:@"Card"],
         "title payload travels intact");
  }

  /* --- pasting is just an add command over pasteboard contents --- */
  {
    VEClip *rich = AssetClip(@"Pasted", 6.0);
    rich.volume = 0.4;
    [VETimelinePasteboard copyClips:@[ rich ]];

    VETimeline *tl = TimelineWithMainClips();
    NSArray<VEClip *> *fromBoard = [VETimelinePasteboard clipsFromPasteboard];
    VEAddClipsCommand *paste =
      [[VEAddClipsCommand alloc] initWithTimeline:tl
                                            clips:fromBoard
                                         onTrack:VETrackKindMusic
                                          atTime:0.0];
    PASS([paste execute] == YES, "paste-as-add executes");
    PASS([[tl trackForKind:VETrackKindMusic].clips count] == 1,
         "pasted clip landed on the music track");
    PASS_NEAR([tl trackForKind:VETrackKindMusic].clips[0].volume, 0.4,
              "pasted clip carries copied properties");

    [paste undo];
    PASS([[tl trackForKind:VETrackKindMusic].clips count] == 0,
         "undo removes the pasted clip");
  }

  [arp release];
  return 0;
}
