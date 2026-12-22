/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A clip on an overlay track has no neighbour, so a transition at its
 * beginning or end is one between the clip and the film below it. Each
 * one looks like its name, not like a fade.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

#import "Testing.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Engine/VEMediaFeatures.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "../../Model/VETransitionModel.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

enum { W = 320, H = 180 };

/* Red, green and blue of a small area around a point given in parts of
 * the frame. */
typedef struct { double r, g, b; } Colour;

static Colour at(NSData *picture, double x, double y)
{
  Colour c = { 0, 0, 0 };
  const unsigned char *bytes = [picture bytes];
  if ([picture length] != W * H * 3)
    return c;
  int left = (int)(x * W) - 3, top = (int)(y * H) - 3;
  for (int j = top; j < top + 6; j++)
    for (int i = left; i < left + 6; i++)
      {
        const unsigned char *p = bytes + (j * W + i) * 3;
        c.r += p[0] / 36.0;
        c.g += p[1] / 36.0;
        c.b += p[2] / 36.0;
      }
  return c;
}

static BOOL near(Colour c, double r, double g, double b)
{
  return fabs(c.r - r) < 25.0 && fabs(c.g - g) < 25.0 && fabs(c.b - b) < 25.0;
}

/* The film below is grey, the overlay red, green, blue and yellow. */
static BOOL isFilm(Colour c)
{
  return near(c, 102, 102, 102);
}

static BOOL isRed(Colour c)
{
  return near(c, 254, 0, 0);
}

static BOOL isGreen(Colour c)
{
  return near(c, 0, 255, 0);
}

static VEClip *clipOf(VEProject *project, NSString *path)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.durationSeconds = 4.0;
  asset.width = 320;
  asset.height = 180;
  asset.hasAudio = YES;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = 0.0;
  clip.sourceOut = 4.0;
  return clip;
}

/* The overlay's transitions take the first and the last second. */
static VEMLTEngine *filmWith(NSString *in, NSString *out,
                             void (^change)(VEClip *))
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = W;
  project.settings.height = H;
  [project.timeline appendClipsToMain: @[ clipOf(project, VETestGreyMP4()) ]];
  VEClip *clip = clipOf(project, VETestCornersMP4());
  if (in != nil)
    clip.transitionIn = [[VETransitionModel transitionWithID: in
                                             durationSeconds: 1.0]
                           autorelease];
  if (out != nil)
    clip.transitionOut = [[VETransitionModel transitionWithID: out
                                              durationSeconds: 1.0]
                            autorelease];
  if (change)
    change(clip);
  [[project.timeline trackForKind: VETrackKindOverlay] addClip: clip];
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  NSError *error = nil;
  if (![engine synchronizeWithProject: project error: &error])
    fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
  return engine;
}

/* What both ends must look like half a second in; the middle of
 * the clip is the clip. */
static void check(NSString *transition, const char *what,
                  BOOL (^arriving)(NSData *), BOOL (^leaving)(NSData *))
{
  VEMLTEngine *engine = filmWith(transition, transition, NULL);
  NSData *whole = VETestEnginePicture(engine, 2.0, W, H);
  PASS(isRed(at(whole, 0.05, 0.1)) && isGreen(at(whole, 0.95, 0.1)),
       "%s: the clip stands there in the middle", what);
  PASS(arriving(VETestEnginePicture(engine, 0.481, W, H)),
       "%s: halfway in", what);
  PASS(leaving(VETestEnginePicture(engine, 3.481, W, H)),
       "%s: halfway out", what);
  PASS([VEMediaFeatures canUseTransition: transition],
       "%s: and is offered", what);
}

static NSString *describe(NSData *p)
{
  NSMutableString *s = [NSMutableString string];
  for (int y = 0; y < 3; y++)
    for (int x = 0; x < 5; x++)
      {
        Colour c = at(p, 0.05 + 0.225 * x, 0.1 + 0.4 * y);
        [s appendFormat: @"%.0f,%.0f,%.0f%s", c.r, c.g, c.b,
                         x == 4 ? "\n" : " "];
      }
  return s;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  VETestFixtureDir();
  BOOL (^told)(BOOL, NSData *) = ^BOOL(BOOL right, NSData *p) {
    if (!right)
      fprintf(stderr, "%s\n", [describe(p) UTF8String]);
    return right;
  };

  /* Half of the clip and half of the film everywhere. */
  BOOL (^mixed)(NSData *) = ^BOOL(NSData *p) {
    return told(near(at(p, 0.05, 0.1), 178, 51, 51)
                && near(at(p, 0.95, 0.1), 51, 178, 51), p);
  };
  check(VETransitionDissolve, "dissolve", mixed, mixed);

  /* A wipe uncovers what comes in the direction it is named after. */
  BOOL (^clipLeft)(NSData *) = ^BOOL(NSData *p) {
    return told(isRed(at(p, 0.05, 0.1)) && isRed(at(p, 0.4, 0.1))
                && isFilm(at(p, 0.6, 0.1)) && isFilm(at(p, 0.95, 0.9)), p);
  };
  BOOL (^clipRight)(NSData *) = ^BOOL(NSData *p) {
    return told(isFilm(at(p, 0.05, 0.1)) && isFilm(at(p, 0.4, 0.9))
                && isGreen(at(p, 0.6, 0.1)) && isGreen(at(p, 0.95, 0.1)), p);
  };
  check(VETransitionWipeRight, "wipe right", clipLeft, clipRight);
  check(VETransitionWipeLeft, "wipe left", clipRight, clipLeft);

  /* About half of the pixels of each. */
  BOOL (^grains)(NSData *) = ^BOOL(NSData *p) {
    const unsigned char *bytes = [p bytes];
    int clip = 0, film = 0, count = 0;
    for (int y = 10; y < 80; y++)
      for (int x = 10; x < 150; x++, count++)
        {
          const unsigned char *q = bytes + (y * W + x) * 3;
          if (q[0] > 200)
            clip++;
          else if (q[0] < 150)
            film++;
        }
    return told(clip > count / 4 && film > count / 4, p);
  };
  check(VETransitionRandomDissolve, "random dissolve", grains, grains);

  BOOL (^dark)(NSData *) = ^BOOL(NSData *p) {
    return told(near(at(p, 0.05, 0.1), 127, 0, 0)
                && near(at(p, 0.95, 0.1), 0, 127, 0), p);
  };
  check(VETransitionFadeToBlack, "through black", dark, dark);
  BOOL (^bright)(NSData *) = ^BOOL(NSData *p) {
    return told(near(at(p, 0.05, 0.1), 255, 127, 127)
                && near(at(p, 0.95, 0.1), 127, 255, 127), p);
  };
  check(VETransitionFadeToWhite, "through white", bright, bright);

  /* It comes in from the right, squeezed, and goes back there. */
  BOOL (^squeezed)(NSData *) = ^BOOL(NSData *p) {
    return told(isFilm(at(p, 0.05, 0.1)) && isFilm(at(p, 0.45, 0.9))
                && isRed(at(p, 0.6, 0.1)) && isGreen(at(p, 0.9, 0.1)), p);
  };
  check(VETransitionSqueeze, "squeeze", squeezed, squeezed);
  BOOL (^small)(NSData *) = ^BOOL(NSData *p) {
    return told(isFilm(at(p, 0.05, 0.1)) && isFilm(at(p, 0.95, 0.9))
                && isRed(at(p, 0.4, 0.4)) && isGreen(at(p, 0.6, 0.4)), p);
  };
  check(VETransitionGrowIn, "grow in", small, small);
  BOOL (^flying)(NSData *) = ^BOOL(NSData *p) {
    return told(isFilm(at(p, 0.05, 0.9)) && isFilm(at(p, 0.05, 0.1))
                && isGreen(at(p, 0.8, 0.3)), p);
  };
  check(VETransitionFlyIn, "fly in", flying, flying);

  /* A cut is none. */
  NSData *first =
    VETestEnginePicture(filmWith(VETransitionCut, nil, NULL), 0.02, W, H);
  PASS(isRed(at(first, 0.05, 0.1)), "a cut shows the clip at once");

  /* A small picture is wiped within its own edges. */
  NSData *inset = VETestEnginePicture(
    filmWith(VETransitionWipeRight, nil, ^(VEClip *clip) {
      [clip.scaleKeyframes setValue: 0.5 atTime: 0.0];
    }), 0.5, W, H);
  PASS(isRed(at(inset, 0.45, 0.4)) && isFilm(at(inset, 0.55, 0.4))
       && isFilm(at(inset, 0.1, 0.4)),
       "a small picture is wiped within its own edges");

  /* The sound comes and goes with the picture. */
  VEMLTEngine *engine =
    filmWith(VETransitionWipeRight, VETransitionDissolve, NULL);
  VETestSound sound = VETestEngineSound(engine, 0.0, 4.0, 0);
  double level[4];
  const double when[] = { 0.4, 1.5, 3.4, 3.8 };
  for (int i = 0; i < 4; i++)
    {
      VETestSound part = VETestPartOfSound(sound, when[i], 0.2);
      level[i] = VETestLevelOfFrequency(part, 440.0);
      VETestFreeSound(part);
    }
  VETestFreeSound(sound);
  PASS(level[1] > 0.1 && level[0] > 0.3 * level[1]
       && level[0] < 0.7 * level[1] && level[2] > 0.3 * level[1]
       && level[2] < 0.7 * level[1] && level[3] < 0.25 * level[1],
       "the sound comes and goes with it (%.3f %.3f %.3f %.3f)",
       level[0], level[1], level[2], level[3]);

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
