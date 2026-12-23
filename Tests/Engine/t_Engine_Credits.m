/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Titles of several lines: they are aligned with each other, and with a
 * title style that moves they roll through the frame as credits do.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

#import "Testing.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

enum { W = 320, H = 180 };

/* Where the bright pixels are, between two rows. */
typedef struct
{
  int count, left, right, top, bottom;
} Extent;

static Extent textIn(NSData *picture, int from, int to)
{
  Extent e = { 0, W, -1, H, -1 };
  const unsigned char *p = [picture bytes];
  if ([picture length] != W * H * 3)
    return e;
  for (int y = from; y < to; y++)
    for (int x = 0; x < W; x++)
      if (p[(y * W + x) * 3] > 150)
        {
          e.count++;
          e.left = MIN(e.left, x);
          e.right = MAX(e.right, x);
          e.top = MIN(e.top, y);
          e.bottom = MAX(e.bottom, y);
        }
  return e;
}

static VEMLTEngine *film(NSDictionary *payload, double seconds,
                         VEProject **outProject)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = W;
  project.settings.height = H;
  VEClip *clip = [[VEClip titleClipWithText: payload[VETitleTextKey]
                            durationSeconds: seconds] autorelease];
  NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:
    @{ VETitleFontSizeKey: @20, VETitleColorHexKey: @"#FFFFFF",
       VETitleBackgroundColorHexKey: @"#000060" }];
  [all addEntriesFromDictionary: payload];
  clip.titlePayload = all;
  [[project.timeline trackForKind: VETrackKindTitles] addClip: clip];
  if (outProject)
    *outProject = project;
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  NSError *error = nil;
  if (![engine synchronizeWithProject: project error: &error])
    fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
  return engine;
}

static void checkLines(void)
{
  NSString *text = @"HHHHHHHHHH\nHHH";
  struct { NSString *name; int kind; } ways[] =
    { { @"left", -1 }, { @"center", 0 }, { @"right", 1 } };
  for (int i = 0; i < 3; i++)
    {
      NSData *p = VETestEnginePicture(
        film(@{ VETitleTextKey: text, VETitleAlignmentKey: ways[i].name },
             2.0, NULL), 1.0, W, H);
      Extent all = textIn(p, 0, H);
      int middle = (all.top + all.bottom) / 2;
      Extent a = textIn(p, 0, middle), b = textIn(p, middle, H);
      double off = ways[i].kind < 0 ? a.left - b.left
        : ways[i].kind > 0 ? a.right - b.right
          : (a.left + a.right - b.left - b.right) / 2.0;
      PASS(a.count > 0 && b.count > 0 && fabs(off) <= 1.5
           && a.right - a.left > 2 * (b.right - b.left),
           "%s: two lines are aligned with each other (%.1f)",
           ways[i].name.UTF8String, off);
      PASS(abs(all.top + all.bottom - H) < 12,
           "%s: and stand in the middle", ways[i].name.UTF8String);
    }
}

static void checkRoll(void)
{
  /* Twelve lines of 20 pixels are higher than the frame. */
  NSMutableArray *lines = [NSMutableArray array];
  for (int i = 0; i < 12; i++)
    [lines addObject: i == 11 ? @"HHHHHHHHHHHHHH" : @"HHHH"];
  VEProject *project = nil;
  VEMLTEngine *engine =
    film(@{ VETitleTextKey: [lines componentsJoinedByString: @"\n"],
            VETitleAnimationDurationKey: @5.0 }, 4.0, &project);
  Extent first = textIn(VETestEnginePicture(engine, 0.01, W, H), 0, H);
  Extent early = textIn(VETestEnginePicture(engine, 0.5, W, H), 0, H);
  Extent middle = textIn(VETestEnginePicture(engine, 2.0, W, H), 0, H);
  Extent late = textIn(VETestEnginePicture(engine, 3.5, W, H), 0, H);
  Extent last = textIn(VETestEnginePicture(engine, 3.97, W, H), 0, H);
  PASS(first.count == 0 && last.count == 0,
       "credits begin below the frame and end above it (%d, %d)",
       first.count, last.count);
  PASS(early.top > H / 2 && early.bottom > H - 20,
       "they come in from below (%d)", early.top);
  PASS(middle.top < 20 && middle.bottom > H - 20,
       "fill the frame in the middle (%d to %d)", middle.top, middle.bottom);
  PASS(late.bottom < H / 2 && late.top < 20
       && late.right - late.left > 2 * (early.right - early.left),
       "and leave with their last line (%d)", late.bottom);

  /* At one speed: the end of the last line at three moments. */
  int at[3];
  const double when[] = { 2.89, 3.21, 3.53 };
  for (int i = 0; i < 3; i++)
    at[i] = textIn(VETestEnginePicture(engine, when[i], W, H), 0, H).bottom;
  PASS(at[0] - at[1] > 10 && abs((at[0] - at[1]) - (at[1] - at[2])) <= 2,
       "always as fast (%d %d %d)", at[0], at[1], at[2]);

  NSData *picture = VETestEnginePicture(engine, 0.5, W, H);
  const unsigned char *p = [picture bytes];
  PASS(p[2] > 80 && p[2] < 110 && p[(W * H - 1) * 3 + 2] > 80,
       "their background stands still (%d)", p[2]);

  /* The letters are as large as in a title that stands. */
  Extent still = textIn(VETestEnginePicture(
    film(@{ VETitleTextKey: @"HHHH" }, 2.0, NULL), 1.0, W, H), 0, H);
  PASS(abs((early.right - early.left) - (still.right - still.left)) <= 1,
       "and the letters have their size (%d, %d)",
       early.right - early.left, still.right - still.left);

  NSError *error = nil;
  NSString *path = VETestExport(project, @"credits.mp4", @{}, &error);
  double worst = 0.0;
  for (double t = 0.48; t < 3.9; t += 0.6)
    worst = MAX(worst, VETestPictureDifference(
      VETestEnginePicture(engine, t + 0.004, W, H),
      VETestFilePicture(path, t - 0.01, W, H)));
  PASS(path != nil && worst < 6.0, "the exported file shows the same (%.2f)",
       worst);
  NSString *large = VETestExport(project, @"credits-large.mp4",
    @{ @"width": @640, @"height": @360 }, &error);
  PASS(large != nil, "at twice the size as well (%s)",
       error ? error.localizedDescription.UTF8String : "-");
}

static void checkOneLine(void)
{
  VEMLTEngine *engine = film(@{ VETitleTextKey: @"HHHH",
                                VETitleAnimationDurationKey: @1.0 },
                             4.0, NULL);
  Extent first = textIn(VETestEnginePicture(engine, 0.01, W, H), 0, H);
  Extent then = textIn(VETestEnginePicture(engine, 0.7, W, H), 0, H);
  Extent there = textIn(VETestEnginePicture(engine, 1.1, W, H), 0, H);
  Extent last = textIn(VETestEnginePicture(engine, 3.9, W, H), 0, H);
  PASS(first.count == 0 && then.top > there.top && there.count > 0
       && abs(there.top + there.bottom - H) < 12 && last.top == there.top,
       "a single line comes into its place and stays (%d %d %d)",
       then.top, there.top, last.top);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  VETestFixtureDir();
  checkLines();
  checkRoll();
  checkOneLine();
  VETestCleanupFixtures();
  [arp release];
  return 0;
}
