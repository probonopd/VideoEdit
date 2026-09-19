/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Storyline transitions through the real engine (SPEC 16). A red and a
 * blue two-second clip are joined by the transition under test. Dissolves
 * and wipes overlap the clips, so the storyline gets shorter; dips go
 * through black or white without overlapping; the first and last clip
 * fade the storyline in and out. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETransitionModel.h"
#import "VETestFixtures.h"

typedef struct { double r, g, b; } RGB;

static VETransitionModel *transition(NSString *transitionID)
{
  return [[VETransitionModel transitionWithID: transitionID
                              durationSeconds: 1.0] autorelease];
}

/* Red then blue on the storyline; the caller sets the transitions. */
static VEProject *redThenBlue(VEClip **outRed, VEClip **outBlue)
{
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 640;
  settings.height = 360;
  VEProject *project = [[VEProject new] autorelease];
  project.settings = settings;
  VEMediaAsset *red = [[VEMediaAsset new] autorelease];
  red.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  VEMediaAsset *blue = [[VEMediaAsset new] autorelease];
  blue.fileURL = [NSURL fileURLWithPath: VETestBlueMP4()];
  [project addAsset: red];
  [project addAsset: blue];
  VEClip *a = [[VEClip clipWithAssetID: red.uniqueID] autorelease];
  a.sourceOut = 2.0;
  VEClip *b = [[VEClip clipWithAssetID: blue.uniqueID] autorelease];
  b.sourceOut = 2.0;
  [project.timeline appendClipsToMain: @[ a, b ]];
  *outRed = a;
  *outBlue = b;
  return project;
}

static VEMLTEngine *engineFor(VEProject *project)
{
  [project.timeline packMainTrack];
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  NSError *error = nil;
  if (![engine synchronizeWithProject: project error: &error])
    NSLog(@"sync failed: %@", error);
  [engine setPreviewSize: NSMakeSize(320, 180)];
  return engine;
}

/* Colour at a horizontal position (0..1) across the middle of the frame. */
static RGB colourAt(VEMLTEngine *engine, double t, double x)
{
  NSBitmapImageRep *rep = VETestBitmapOf([engine renderFrameAtTime: t]);
  NSColor *c = [rep colorAtX: (NSInteger) ((rep.pixelsWide - 1) * x)
                           y: rep.pixelsHigh / 2];
  RGB rgb = { c.redComponent, c.greenComponent, c.blueComponent };
  return rgb;
}

static BOOL isRed(RGB c)   { return c.r > 0.55 && c.g < 0.3 && c.b < 0.3; }
static BOOL isBlue(RGB c)  { return c.b > 0.35 && c.r < 0.3 && c.g < 0.3; }
static BOOL isWhite(RGB c) { return c.r > 0.8 && c.g > 0.8 && c.b > 0.8; }
static BOOL isBlack(RGB c) { return c.r < 0.12 && c.g < 0.12 && c.b < 0.12; }

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  VEClip *a, *b;
  RGB c;

  /* --- dissolve: overlap, real crossfade, audio mixed as well --- */
  {
    VEProject *project = redThenBlue(&a, &b);
    a.transitionOut = transition(VETransitionDissolve);
    VEMLTEngine *engine = engineFor(project);
    PASS(fabs(engine.duration - 3.0) < 0.1, "%s (got %.2f)",
         "a one second dissolve makes four seconds of clips last three",
         engine.duration);
    PASS(isRed(colourAt(engine, 0.5, 0.5)), "%s", "before the dissolve it is red");
    c = colourAt(engine, 1.5, 0.5);
    PASS(c.r > 0.2 && c.b > 0.2 && MAX(c.r, c.b) > 0.4,
         "%s (r=%.2f g=%.2f b=%.2f)",
         "halfway through it shows both clips, not black", c.r, c.g, c.b);
    PASS(isBlue(colourAt(engine, 2.5, 0.5)), "%s", "after it it is blue");
    NSString *xml = engine.mltXMLString;
    PASS([xml rangeOfString: @">mix<"].location != NSNotFound, "%s",
         "the audio of both clips is crossfaded too");
  }

  /* --- fading in from white: the colour clip comes first in the mix --- */
  {
    VEProject *project = redThenBlue(&a, &b);
    a.transitionIn = transition(VETransitionFadeFromWhite);
    VEMLTEngine *engine = engineFor(project);
    c = colourAt(engine, 0.0, 0.5);
    PASS(isWhite(c), "%s (r=%.2f g=%.2f b=%.2f)", "it starts white", c.r, c.g, c.b);
    c = colourAt(engine, 0.5, 0.5);
    PASS(c.r > 0.9 && c.g > 0.3 && c.g < 0.7, "%s (r=%.2f g=%.2f b=%.2f)",
         "and is halfway to red after half a second", c.r, c.g, c.b);
    PASS([engine.mltXMLString rangeOfString: @">mix<"].location != NSNotFound,
         "%s", "and fades the sound in as well");
  }

  /* --- dips keep the length and go through the colour --- */
  {
    VEProject *project = redThenBlue(&a, &b);
    a.transitionOut = transition(VETransitionFadeToWhite);
    VEMLTEngine *engine = engineFor(project);
    PASS(fabs(engine.duration - 4.0) < 0.1, "%s (got %.2f)",
         "a dip does not shorten the storyline", engine.duration);
    c = colourAt(engine, 2.0, 0.5);
    PASS(isWhite(c), "%s (r=%.2f g=%.2f b=%.2f)",
         "a dip to white is white at the cut", c.r, c.g, c.b);
    PASS(isRed(colourAt(engine, 1.0, 0.5)) && isBlue(colourAt(engine, 3.0, 0.5)),
         "%s", "outside the dip both clips are untouched");
  }
  {
    VEProject *project = redThenBlue(&a, &b);
    a.transitionOut = transition(VETransitionFadeToBlack);
    VEMLTEngine *engine = engineFor(project);
    c = colourAt(engine, 2.0, 0.5);
    PASS(isBlack(c), "%s (r=%.2f g=%.2f b=%.2f)",
         "a dip to black is black at the cut", c.r, c.g, c.b);
  }

  /* --- a wipe moves across the frame --- */
  {
    VEProject *project = redThenBlue(&a, &b);
    a.transitionOut = transition(VETransitionWipeRight);
    VEMLTEngine *engine = engineFor(project);
    /* the fixture clips are coloured between 15% and 85% of the width */
    PASS(isBlue(colourAt(engine, 1.5, 0.25)) && isRed(colourAt(engine, 1.5, 0.75)),
         "%s", "halfway through a wipe to the right the next clip fills the left half");
    PASS(isRed(colourAt(engine, 1.1, 0.75)) && isBlue(colourAt(engine, 1.9, 0.25)),
         "%s", "the wipe starts on the left and ends on the right");
  }

  /* --- the storyline fades in and out --- */
  {
    VEProject *project = redThenBlue(&a, &b);
    a.transitionIn = transition(VETransitionFadeFromBlack);
    b.transitionOut = transition(VETransitionFadeToWhite);
    VEMLTEngine *engine = engineFor(project);
    PASS(isBlack(colourAt(engine, 0.0, 0.5)), "%s", "it fades in from black");
    PASS(isRed(colourAt(engine, 1.5, 0.5)), "%s", "and is red once faded in");
    c = colourAt(engine, 3.96, 0.5);
    PASS(isWhite(c), "%s (r=%.2f g=%.2f b=%.2f)",
         "it fades out to white", c.r, c.g, c.b);
  }

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
