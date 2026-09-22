/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Storyline transitions through the real engine (SPEC 16). A red and a
 * blue two-second clip are joined by the transition under test. Dissolves
 * and wipes overlap the clips, so the storyline gets shorter; dips go
 * through black or white without overlapping; the first and last clip
 * fade the storyline in and out. The moves (Squeeze, Zoom In, Fly In)
 * travel the arriving picture over the outgoing one, which is held still
 * while they do, as the effects machines of broadcast television did. */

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

/* Colour anywhere in the frame, both coordinates 0..1 from the top left.
 * The fixtures are 4:3 in a 16:9 frame, so only the middle 3/4 of the
 * width carries picture; sample inside it. */
static RGB colourAtPoint(VEMLTEngine *engine, double t, double x, double y)
{
  NSBitmapImageRep *rep = VETestBitmapOf([engine renderFrameAtTime: t]);
  NSColor *c = [rep colorAtX: (NSInteger) ((rep.pixelsWide - 1) * x)
                           y: (NSInteger) ((rep.pixelsHigh - 1) * y)];
  RGB rgb = { c.redComponent, c.greenComponent, c.blueComponent };
  return rgb;
}

/* How much of the frame is close to white, for the border of a move. */
static double whiteShare(VEMLTEngine *engine, double t)
{
  NSBitmapImageRep *rep = VETestBitmapOf([engine renderFrameAtTime: t]);
  NSInteger white = 0, total = 0;
  for (NSInteger y = 0; y < rep.pixelsHigh; y += 2)
    for (NSInteger x = 0; x < rep.pixelsWide; x += 2)
      {
        NSColor *c = [rep colorAtX: x y: y];
        total++;
        if (c.redComponent > 0.75 && c.greenComponent > 0.75
            && c.blueComponent > 0.75)
          white++;
      }
  return total > 0 ? (double)white / (double)total : 0.0;
}

/* How wide the arriving picture is at that moment, as a part of the
 * frame: from the middle outwards until the outgoing red shows again. */
static double arrivingWidth(VEMLTEngine *engine, double t)
{
  NSBitmapImageRep *rep = VETestBitmapOf([engine renderFrameAtTime: t]);
  NSInteger y = rep.pixelsHigh / 2;
  NSInteger middle = rep.pixelsWide / 2;
  NSInteger left = middle, right = middle;
  while (left > 0
         && [rep colorAtX: left - 1 y: y].redComponent < 0.55)
    left--;
  while (right < rep.pixelsWide - 1
         && [rep colorAtX: right + 1 y: y].redComponent < 0.55)
    right++;
  return (double)(right - left) / (double)rep.pixelsWide;
}

/* How much of the frame is close to green, for a border of one's own. */
static double greenShare(VEMLTEngine *engine, double t)
{
  NSBitmapImageRep *rep = VETestBitmapOf([engine renderFrameAtTime: t]);
  NSInteger green = 0, total = 0;
  for (NSInteger y = 0; y < rep.pixelsHigh; y += 2)
    for (NSInteger x = 0; x < rep.pixelsWide; x += 2)
      {
        NSColor *c = [rep colorAtX: x y: y];
        total++;
        if (c.greenComponent > 0.6 && c.redComponent < 0.4
            && c.blueComponent < 0.4)
          green++;
      }
  return total > 0 ? (double)green / (double)total : 0.0;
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

  /* --- moves: the arriving picture travels over the held outgoing one --- */
  {
    VEProject *project = redThenBlue(&a, &b);
    a.transitionOut = transition(VETransitionSqueeze);
    VEMLTEngine *engine = engineFor(project);
    PASS(fabs(engine.duration - 3.0) < 0.1,
         "a squeeze overlaps the clips like a dissolve (%.2f s)",
         engine.duration);
    PASS(isRed(colourAtPoint(engine, 1.5, 0.2, 0.5))
         && isBlue(colourAtPoint(engine, 1.5, 0.8, 0.5)),
         "halfway through a squeeze the new picture has taken the right"
         " side and the old one still holds the left");
    PASS(isBlue(colourAtPoint(engine, 2.5, 0.2, 0.5)),
         "and afterwards it fills the frame");
  }

  {
    VEProject *project = redThenBlue(&a, &b);
    a.transitionOut = transition(VETransitionGrowIn);
    VEMLTEngine *engine = engineFor(project);
    PASS(isBlue(colourAtPoint(engine, 1.5, 0.5, 0.5)),
         "halfway through a grow in the new picture is in the middle");
    PASS(isRed(colourAtPoint(engine, 1.5, 0.2, 0.08))
         && isRed(colourAtPoint(engine, 1.5, 0.8, 0.92)),
         "with the old one still in the corners");
  }

  {
    VEProject *project = redThenBlue(&a, &b);
    a.transitionOut = transition(VETransitionFlyIn);
    VEMLTEngine *engine = engineFor(project);
    PASS(isRed(colourAtPoint(engine, 1.5, 0.2, 0.9)),
         "halfway through a fly in the old picture is still there");
    double border = whiteShare(engine, 1.5);
    PASS(border > 0.005 && border < 0.2,
         "and the arriving picture has a bright border around it"
         " (%.1f%% of the frame)", border * 100.0);
    PASS(whiteShare(engine, 2.5) < 0.002,
         "which is gone once it has arrived");
  }

  /* --- a move eases in and out instead of travelling at one speed --- */
  {
    VEProject *project = redThenBlue(&a, &b);
    a.transitionOut = transition(VETransitionGrowIn);
    VEMLTEngine *engine = engineFor(project);
    /* A quarter into the move an even speed would have it a quarter of
     * the way; eased it is only an eighth, and three quarters in it is
     * seven eighths of the way. The picture kept its shape, so a 4:3
     * fixture covers three quarters of the width it travels in. */
    double early = arrivingWidth(engine, 1.25);
    double late = arrivingWidth(engine, 1.75);
    PASS(early < 0.15, "a quarter into a move the picture is still small"
         " (%.2f of the frame, an even speed would be 0.19)", early);
    PASS(late > 0.62, "and three quarters in it has nearly arrived"
         " (%.2f of the frame, an even speed would be 0.56)", late);
  }

  /* --- the border of a move is the one the transition carries --- */
  {
    VEProject *project = redThenBlue(&a, &b);
    VETransitionModel *fly = transition(VETransitionFlyIn);
    fly.borderWidth = 0.08;
    fly.borderColorHex = @"#00FF00";
    a.transitionOut = fly;
    VEMLTEngine *engine = engineFor(project);
    PASS(greenShare(engine, 1.5) > 0.01,
         "a green border is drawn in green (%.1f%% of the frame)",
         greenShare(engine, 1.5) * 100.0);
    PASS(whiteShare(engine, 1.5) < 0.002, "and not in white any more");
  }

  {
    VEProject *project = redThenBlue(&a, &b);
    VETransitionModel *squeeze = transition(VETransitionSqueeze);
    squeeze.borderWidth = 0.1;
    squeeze.borderColorHex = @"#FFFFFF";
    a.transitionOut = squeeze;
    VEMLTEngine *engine = engineFor(project);
    PASS(whiteShare(engine, 1.6) > 0.01,
         "a move without a border of its own takes the one it is given"
         " (%.1f%% of the frame)", whiteShare(engine, 1.6) * 100.0);
  }

  /* --- the outgoing picture is held while a move runs --- */
  {
    VEProjectSettings *settings = [VEProjectSettings defaultSettings];
    settings.fps = 25.0;
    settings.width = 320;
    settings.height = 180;
    VEProject *project = [[VEProject new] autorelease];
    project.settings = settings;
    VEMediaAsset *ramp = [[VEMediaAsset new] autorelease];
    ramp.fileURL = [NSURL fileURLWithPath: VETestRampMP4()];
    ramp.durationSeconds = 4.0;
    VEMediaAsset *blue = [[VEMediaAsset new] autorelease];
    blue.fileURL = [NSURL fileURLWithPath: VETestBlueMP4()];
    [project addAsset: ramp];
    [project addAsset: blue];
    VEClip *first = [[VEClip clipWithAssetID: ramp.uniqueID] autorelease];
    /* The middle of the ramp, where it is neither black nor white yet. */
    first.sourceOut = 2.0;
    VEClip *second = [[VEClip clipWithAssetID: blue.uniqueID] autorelease];
    second.sourceOut = 2.0;
    [project.timeline appendClipsToMain: @[ first, second ]];
    first.transitionOut = transition(VETransitionGrowIn);
    VEMLTEngine *engine = engineFor(project);
    /* The ramp brightens as it runs, so a picture that keeps playing
     * under the arriving one would be brighter at the end of the move. */
    /* Outside the arriving picture, which has grown to the middle half
     * of the frame by then. */
    double atStart = colourAtPoint(engine, 1.05, 0.2, 0.5).r;
    double atMiddle = colourAtPoint(engine, 1.5, 0.2, 0.5).r;
    PASS(atStart > 0.1 && atStart < 0.9,
         "the ramp is still rising where the move starts (%.2f)", atStart);
    PASS(fabs(atMiddle - atStart) < 0.05,
         "and the outgoing picture is held still while the move runs"
         " (%.2f then %.2f)", atStart, atMiddle);
  }

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
