/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* VEMLTEngine graph rendering: two back-to-back color clips on the main
 * storyline must composite in order - red at t=1, blue at t=3 - and the
 * engine must report the full timeline duration. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "VETestFixtures.h"

/* Builds the canonical 4s project: red 0..2 then blue 2..4 on main. */
static VEProject *makeRedBlueProject(void)
{
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 640;
  settings.height = 360;

  VEProject *project = [VEProject new];
  project.settings = settings;

  VEMediaAsset *red = [VEMediaAsset new];
  red.name = @"red";
  red.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  VEMediaAsset *blue = [VEMediaAsset new];
  blue.name = @"blue";
  blue.fileURL = [NSURL fileURLWithPath: VETestBlueMP4()];
  [project addAsset: red];
  [project addAsset: blue];

  VEClip *redClip = [VEClip clipWithAssetID: red.uniqueID];
  redClip.sourceIn = 0.0;
  redClip.sourceOut = 2.0;
  VEClip *blueClip = [VEClip clipWithAssetID: blue.uniqueID];
  blueClip.sourceIn = 0.0;
  blueClip.sourceOut = 2.0;
  [project.timeline appendClipsToMain: @[ redClip, blueClip ]];
  return project;
}

/* Center pixel as unsigned char RGB triple. */
static BOOL centerPixel(NSImage *image, double *r, double *g, double *b)
{
  NSBitmapImageRep *rep = VETestBitmapOf(image);
  if (!rep)
    return NO;
  NSColor *c =
    [rep colorAtX: rep.pixelsWide / 2 y: rep.pixelsHigh / 2];
  if (!c)
    return NO;
  *r = c.redComponent;
  *g = c.greenComponent;
  *b = c.blueComponent;
  return YES;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VEProject *project = makeRedBlueProject();
  PASS(project.timeline.mainTrack.clips.count == 2,
       "%s", "fixture places both clips on the main track");

  VEMLTEngine *engine = [VEMLTEngine new];
  NSError *error = nil;
  BOOL synced = [engine synchronizeWithProject: project error: &error];
  PASS(synced == YES,
       "%s (%s)", "synchronizeWithProject succeeds",
       error ? error.localizedDescription.UTF8String : "-");

  [engine setPreviewSize: NSMakeSize(320, 180)];

  /* --- frame at 1s is inside the red clip --- */
  {
    NSImage *frame = [engine renderFrameAtTime: 1.0];
    PASS(frame != nil, "%s", "renderFrameAtTime:1.0 returns an image");
    double r = 0, g = 0, b = 0;
    BOOL got = frame ? centerPixel(frame, &r, &g, &b) : NO;
    PASS(got == YES, "%s", "center pixel readable");
    PASS(got && r > 0.55 && r > g + 0.25 && r > b + 0.25,
         "%s (r=%.2f g=%.2f b=%.2f)",
         "frame at 1s is reddish at center", r, g, b);
  }

  /* --- frame at 3s is inside the blue clip --- */
  {
    NSImage *frame = [engine renderFrameAtTime: 3.0];
    PASS(frame != nil, "%s", "renderFrameAtTime:3.0 returns an image");
    double r = 0, g = 0, b = 0;
    BOOL got = frame ? centerPixel(frame, &r, &g, &b) : NO;
    PASS(got && b > 0.35 && b > r + 0.15 && b > g + 0.1,
         "%s (r=%.2f g=%.2f b=%.2f)",
         "frame at 3s is bluish at center", r, g, b);
  }

  /* --- duration covers both clips --- */
  {
    double duration = engine.duration;
    PASS(duration > 3.5 && duration < 4.5,
         "%s (got %.3f)", "engine duration is about four seconds",
         duration);
  }

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
