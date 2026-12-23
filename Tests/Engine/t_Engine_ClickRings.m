/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Click highlights: a ring is where and when the mouse was clicked in the
 * recording, also when the clip is trimmed, faster, backwards or placed
 * elsewhere in the frame. Measured on rendered frames. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#include <math.h>
#import "Testing.h"

#import "VEMLTEngine.h"
#import "VEClip.h"
#import "VEEffect.h"
#import "VEEffectCatalog.h"
#import "VEInputEvents.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VEMediaAsset.h"
#import "VETimeline.h"
#import "VETestFixtures.h"

static NSString *eventsPath;

/* What is not dark in the frame, as a rectangle counted from the top left,
 * and its mean color. */
static NSRect LitPart(NSImage *image, NSColor **color)
{
  NSBitmapImageRep *rep = VETestBitmapOf(image);
  NSInteger left = 9999, top = 9999, right = -1, bottom = -1, count = 0;
  double r = 0.0, g = 0.0, b = 0.0;
  for (NSInteger y = 0; y < rep.pixelsHigh; y++)
    for (NSInteger x = 0; x < rep.pixelsWide; x++)
      {
        NSColor *c = [rep colorAtX: x y: y];
        if ([c redComponent] + [c greenComponent] + [c blueComponent] < 0.7)
          continue;
        left = MIN(left, x); right = MAX(right, x);
        top = MIN(top, y); bottom = MAX(bottom, y);
        r += [c redComponent]; g += [c greenComponent];
        b += [c blueComponent];
        count++;
      }
  if (count == 0)
    return NSZeroRect;
  if (color != NULL)
    *color = [NSColor colorWithCalibratedRed: r / count green: g / count
                                        blue: b / count alpha: 1.0];
  return NSMakeRect(left, top, right - left + 1, bottom - top + 1);
}

/* Four seconds of a black recording with clicks at 1 s and at 3 s. */
static VEClip *AddRecording(VEProject *project, int width)
{
  NSString *path = [VETestFixtureDir() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"black-%d.mp4", width]];
  if (![[NSFileManager defaultManager] fileExistsAtPath: path])
    VETestRunShell([NSString stringWithFormat:
      @"ffmpeg -v error -y -f lavfi -i color=c=black:s=%dx180:r=25 -t 4 "
      @"-c:v libx264 -pix_fmt yuv420p '%@'", width, path]);
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.mediaType = VEMediaTypeVideo;
  asset.width = width;
  asset.height = 180;
  asset.framesPerSecond = 25.0;
  asset.durationSeconds = 4.0;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = 0.0;
  clip.sourceOut = 4.0;

  eventsPath = [[path stringByDeletingPathExtension]
                 stringByAppendingPathExtension: @"events"];
  [[NSString stringWithFormat: @"%@\n1.000 click 0 1 80 60\n"
     @"2.000 key 8 s\n3.000 click 0 1 160 120\n",
     [VEInputEvents headerForPictureSize: NSMakeSize(width, 180)]]
    writeToFile: eventsPath atomically: YES encoding: NSUTF8StringEncoding
          error: NULL];
  VEEffect *effect = [[[VEEffectCatalog freshEffectWithID: @"clicks"] copy]
                       autorelease];
  [effect setNumber: 20.0 forParameterNamed: @"size"];
  effect.filePath = eventsPath;
  [clip.effects addObject: effect];
  return clip;
}

static VEProject *NewProject(void)
{
  VEProject *project = [[VEProject new] autorelease];
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 320;
  settings.height = 180;
  project.settings = settings;
  return project;
}

static NSRect LitAt(VEProject *project, double time, NSColor **color)
{
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  NSError *error = nil;
  if (![engine synchronizeWithProject: project error: &error])
    {
      NSLog(@"%@", error);
      return NSZeroRect;
    }
  [engine setPreviewSize: NSMakeSize(320, 180)];
  return LitPart([engine renderFrameAtTime: time], color);
}

static BOOL IsAround(NSRect rect, double x, double y, double size)
{
  BOOL right = fabs(NSMidX(rect) - x) < 2.0 && fabs(NSMidY(rect) - y) < 2.0
    && fabs(NSWidth(rect) - size) < 4.0 && fabs(NSHeight(rect) - size) < 4.0;
  if (!right)
    NSLog(@"the ring is at %@", NSStringFromRect(rect));
  return right;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEProject *project = NewProject();
  VEClip *clip = AddRecording(project, 320);
  [project.timeline appendClipsToMain: @[ clip ]];
  PASS(NSIsEmptyRect(LitAt(project, 0.9, NULL)), "no ring before the click");
  NSColor *color = nil;
  PASS(IsAround(LitAt(project, 1.24, &color), 80, 60, 36),
       "the ring is around the place of the click");
  PASS([color redComponent] > 0.6 && [color greenComponent] > 0.5
       && [color blueComponent] < 0.3, "it is yellow (%s)",
       [[color description] UTF8String]);
  PASS(NSIsEmptyRect(LitAt(project, 1.9, NULL)), "and goes away");
  PASS(IsAround(LitAt(project, 3.24, NULL), 160, 120, 36),
       "the second click has its own place");
  [clip.effects[0] setNumber: 240.0 forParameterNamed: @"hue"];
  LitAt(project, 1.24, &color);
  PASS([color blueComponent] > 0.6 && [color redComponent] < 0.3,
       "the color can be changed");

  /* Cut off at the start, and with something in front. */
  project = NewProject();
  VEClip *first = AddRecording(project, 320);
  [first.effects removeAllObjects];
  first.sourceOut = 2.0;
  clip = AddRecording(project, 320);
  clip.sourceIn = 2.0;
  [project.timeline appendClipsToMain: @[ first, clip ]];
  PASS(NSIsEmptyRect(LitAt(project, 1.24, NULL))
       && NSIsEmptyRect(LitAt(project, 2.24, NULL)),
       "a click that was cut off has no ring");
  PASS(IsAround(LitAt(project, 3.24, NULL), 160, 120, 36),
       "and the other one follows the trim");

  /* Twice as fast, then backwards. */
  project = NewProject();
  clip = AddRecording(project, 320);
  clip.speed = 2.0;
  [project.timeline appendClipsToMain: @[ clip ]];
  PASS(IsAround(LitAt(project, 0.74, NULL), 80, 60, 36),
       "rings follow the speed");
  clip.speed = 1.0;
  clip.reversed = YES;
  PASS(IsAround(LitAt(project, 1.24, NULL), 160, 120, 36),
       "and the direction");

  /* A recording that is narrower than the film stands in its middle. */
  project = NewProject();
  clip = AddRecording(project, 240);
  [project.timeline appendClipsToMain: @[ clip ]];
  PASS(IsAround(LitAt(project, 1.24, NULL), 120, 60, 36),
       "rings are where the picture is when it has another shape");

  /* Without the file nothing is drawn, and the film still plays. */
  [[NSFileManager defaultManager] removeItemAtPath: eventsPath error: NULL];
  PASS(NSIsEmptyRect(LitAt(project, 1.24, NULL)),
       "a missing file means no rings");

  [arp release];
  return 0;
}
