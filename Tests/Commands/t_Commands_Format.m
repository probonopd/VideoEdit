/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Another frame size or rate for the film is one step, and the clips look
 * the same in the new frame. */

#import <Foundation/Foundation.h>
#include <math.h>
#import "Testing.h"
#import "VEClip+Zoom.h"
#import "VEEffect.h"
#import "VEKeyframes.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VESetFormatCommand.h"
#import "VETimeline.h"
#import "VETrack.h"

static BOOL Near(double a, double b) { return fabs(a - b) < 1e-6; }

static VEClip *Add(VEProject *project, VEClip *clip)
{
  clip.sourceOut = 10.0;
  [[project.timeline trackForKind: VETrackKindOverlay] addClip: clip];
  return clip;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  VEProject *project = [[VEProject new] autorelease];
  project.settings.width = 1920;
  project.settings.height = 1080;
  project.settings.fps = 25.0;
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: @"/film.mp4"];
  asset.width = 1280;
  asset.height = 720;
  [project addAsset: asset];

  VEClip *zoomed =
    Add(project, [[VEClip clipWithAssetID: asset.uniqueID] autorelease]);
  NSRect area = NSMakeRect(0.1, 0.5, 0.25, 0.25);
  [zoomed zoomToArea: area atTime: 0.0 frameSize: NSMakeSize(1920, 1080)];
  VEClip *small =
    Add(project, [[VEClip clipWithAssetID: asset.uniqueID] autorelease]);
  [small.scaleKeyframes setValue: 0.25 atTime: 0.0];
  [small.positionXKeyframes setValue: 600.0 atTime: 0.0];
  [small.positionYKeyframes setValue: -300.0 atTime: 0.0];
  VEEffect *blur = [VEEffect effectWithID: @"blur"
                                   params: @{ @"radius": @8.0 }];
  [small.effects addObject: blur];
  VEClip *title =
    Add(project, [[VEClip titleClipWithText: @"Hello"
                            durationSeconds: 5.0] autorelease]);
  double fontSize = [title.titlePayload[VETitleFontSizeKey] doubleValue];
  NSDictionary *before = [project plistRepresentation];

  VECommandStack *stack = [[VECommandStack new] autorelease];
  [stack executeCommand: [[[VESetFormatCommand alloc]
    initWithProject: project frameSize: NSMakeSize(1080, 1920) fps: 0.0
               name: @"Frame Size"] autorelease]];
  PASS(project.settings.width == 1080 && project.settings.height == 1920
       && project.settings.fps == 25.0, "the film stands upright");

  /* What the zoom showed of the picture is still in the middle. */
  double x = 0.5 - [zoomed.positionXKeyframes valueAtTime: 2.0] / 1080.0 / 4.0;
  double y = 0.5 - [zoomed.positionYKeyframes valueAtTime: 2.0]
    / (1080.0 * 9.0 / 16.0) / 4.0;
  PASS(Near(x, NSMidX(area)) && Near(y, NSMidY(area)),
       "a zoom shows the same part of the picture (%g %g)", x, y);
  PASS(Near([small.positionXKeyframes valueAtTime: 0.0], 600.0 * 1080 / 1920)
       && Near([small.positionYKeyframes valueAtTime: 0.0],
               -300.0 * 1920 / 1080),
       "a small picture stays in its corner");
  PASS(Near([[small.effects firstObject] valueForParameterNamed: @"radius"],
            8.0 * 1080 / 1920), "the blur is as strong as before");
  PASS(Near([title.titlePayload[VETitleFontSizeKey] doubleValue],
            fontSize * 1080 / 1920), "a title takes as much of the width");

  [stack executeCommand: [[[VESetFormatCommand alloc]
    initWithProject: project frameSize: NSZeroSize fps: 50.0
               name: @"Frame Rate"] autorelease]];
  PASS(project.settings.fps == 50.0 && project.settings.width == 1080,
       "the frame rate changes by itself");
  NSDictionary *changed = [project plistRepresentation];

  [stack undo];
  [stack undo];
  PASS_EQUAL([project plistRepresentation], before,
             "two steps back everything is as it was");
  PASS([small.effects count] == 1 && title.titlePayload != nil,
       "in the same clips");
  [stack redo];
  [stack redo];
  PASS_EQUAL([project plistRepresentation], changed, "and forward again");

  VEClip *filling = [[zoomed copy] autorelease];
  filling.fillsFrame = YES;
  VEClip *read = [VEClip clipWithSerializedRepresentation:
                           [filling serializedRepresentation]];
  PASS(read.fillsFrame && !zoomed.fillsFrame
       && [zoomed serializedRepresentation][@"fills-frame"] == nil,
       "filling the frame is written down only when it was chosen");
  [arp release];
  return 0;
}
