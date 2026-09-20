/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VESetClipGeometryCommand (SPEC 23): where an
 * overlay clip sits, how large it is and how far it is turned are one
 * undoable step each, and they are kept as the keyframe value at the start
 * of the clip, which is what the engine reads for a still geometry. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEKeyframes.h"
#import "VEEditingCommands.h"

#define PASS_NEAR(v, want, desc) \
  do { double v_ = (v), w_ = (want); \
       PASS((v_ > w_ - 1e-9) && (v_ < w_ + 1e-9), \
            "%s (got %.4f want %.4f)", desc, v_, w_); } while (0)

static VEClip *OverlayClip(VETimeline *timeline)
{
  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.sourceOut = 4.0;
  [[timeline trackForKind: VETrackKindOverlay] addClip: clip];
  [clip release];
  return clip;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VETimeline *timeline = [VETimeline new];
  VEClip *clip = OverlayClip(timeline);

  PASS(clip.scaleKeyframes.isEmpty && clip.positionXKeyframes.isEmpty,
       "a fresh clip has no geometry of its own");

  VESetClipGeometryCommand *scale =
    [[VESetClipGeometryCommand alloc] initWithTimeline: timeline
                                                clipID: clip.uniqueID
                                             parameter: VEClipGeometryScale
                                                 value: 0.5];
  PASS([scale execute] == YES, "the clip is scaled down");
  PASS_NEAR([clip.scaleKeyframes valueAtTime: 0], 0.5, "to half size");

  VESetClipGeometryCommand *moveX =
    [[VESetClipGeometryCommand alloc] initWithTimeline: timeline
                                                clipID: clip.uniqueID
                                             parameter: VEClipGeometryPositionX
                                                 value: -0.25];
  [moveX execute];
  VESetClipGeometryCommand *moveY =
    [[VESetClipGeometryCommand alloc] initWithTimeline: timeline
                                                clipID: clip.uniqueID
                                             parameter: VEClipGeometryPositionY
                                                 value: 0.75];
  [moveY execute];
  VESetClipGeometryCommand *turn =
    [[VESetClipGeometryCommand alloc] initWithTimeline: timeline
                                                clipID: clip.uniqueID
                                             parameter: VEClipGeometryRotation
                                                 value: 90.0];
  [turn execute];
  PASS_NEAR([clip.positionXKeyframes valueAtTime: 0], -0.25, "moved left");
  PASS_NEAR([clip.positionYKeyframes valueAtTime: 0], 0.75, "and down");
  PASS_NEAR([clip.rotationKeyframes valueAtTime: 0], 90.0, "and turned");

  [turn undo];
  PASS(clip.rotationKeyframes.isEmpty,
       "undoing the first turn leaves no rotation behind");
  [scale undo];
  PASS(clip.scaleKeyframes.isEmpty,
       "undoing the first scaling leaves no scale behind");

  /* A second change to the same parameter goes back to the previous
   * value, not to nothing. */
  [scale redo];
  VESetClipGeometryCommand *scaleAgain =
    [[VESetClipGeometryCommand alloc] initWithTimeline: timeline
                                                clipID: clip.uniqueID
                                             parameter: VEClipGeometryScale
                                                 value: 2.0];
  [scaleAgain execute];
  PASS_NEAR([clip.scaleKeyframes valueAtTime: 0], 2.0, "scaled up");
  [scaleAgain undo];
  PASS_NEAR([clip.scaleKeyframes valueAtTime: 0], 0.5,
            "undo returns the previous size");

  /* Keyframes the user set later stay untouched. */
  [clip.scaleKeyframes setValue: 3.0 atTime: 2.0];
  VESetClipGeometryCommand *scaleStart =
    [[VESetClipGeometryCommand alloc] initWithTimeline: timeline
                                                clipID: clip.uniqueID
                                             parameter: VEClipGeometryScale
                                                 value: 1.0];
  [scaleStart execute];
  PASS_NEAR([clip.scaleKeyframes valueAtTime: 2.0], 3.0,
            "a later keyframe keeps its value");

  VESetClipGeometryCommand *ghost =
    [[VESetClipGeometryCommand alloc] initWithTimeline: timeline
                                                clipID: @"ghost"
                                             parameter: VEClipGeometryScale
                                                 value: 1.0];
  PASS(ghost.isValid == NO, "a clip that is gone cannot be scaled");

  [arp release];
  return 0;
}
