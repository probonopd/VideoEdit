/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Exposure and colour temperature (SPEC 17) reach the picture: raising
 * the exposure brightens the frame, and a warmer temperature moves the
 * colour of a red clip. Measured on the rendered frame, not on the graph,
 * so a filter that is attached but does nothing still fails. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Engine/VEClipFilters.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEEffect.h"
#import "../../Model/VEEffectCatalog.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "VETestFixtures.h"
#include <unistd.h>

/* A two second red clip, with one effect on it when an ID is given. */
static VEProject *redProject(NSString *effectID, NSString *parameter,
                             double value)
{
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 320;
  settings.height = 180;

  VEProject *project = [VEProject new];
  project.settings = settings;

  VEMediaAsset *red = [VEMediaAsset new];
  red.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  [project addAsset: red];
  [red release];

  VEClip *clip = [VEClip clipWithAssetID: project.assets.firstObject.uniqueID];
  clip.sourceIn = 0.0;
  clip.sourceOut = 2.0;
  if (effectID != nil)
    {
      VEEffect *effect = [VEEffectCatalog freshEffectWithID: effectID];
      [effect setNumber: value forParameterNamed: parameter];
      [clip.effects addObject: effect];
    }
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];
  return [project autorelease];
}

/* Mean colour of the frame, for telling a warm picture from a cold one. */
static void meanColor(NSImage *image, double *red, double *blue)
{
  NSBitmapImageRep *rep = VETestBitmapOf(image);
  double r = 0.0, b = 0.0;
  NSInteger count = 0;
  for (NSInteger y = 0; y < rep.pixelsHigh; y += 4)
    for (NSInteger x = 0; x < rep.pixelsWide; x += 4)
      {
        NSColor *c = [rep colorAtX: x y: y];
        r += [c redComponent];
        b += [c blueComponent];
        count++;
      }
  *red = count > 0 ? r / count : -1.0;
  *blue = count > 0 ? b / count : -1.0;
}

static NSImage *renderWith(VEProject *project)
{
  VEMLTEngine *engine = [VEMLTEngine new];
  NSError *error = nil;
  if (![engine synchronizeWithProject: project error: &error])
    {
      [engine release];
      return nil;
    }
  [engine setPreviewSize: NSMakeSize(320, 180)];
  NSImage *frame = [[engine renderFrameAtTime: 1.0] retain];
  [engine release];
  return [frame autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  NSImage *plain = renderWith(redProject(nil, nil, 0.0));
  PASS(plain != nil, "a clip without effects renders");

  NSImage *brighter = renderWith(redProject(@"exposure", @"stops", 1.5));
  PASS(brighter != nil, "and one with the exposure raised");
  /* The fixture is a saturated colour, so the bright end clips early;
   * what the test checks is the direction, not how far it goes. */
  double plainLuma = VETestMeanLuminance(plain);
  double brightLuma = VETestMeanLuminance(brighter);
  PASS(brightLuma > plainLuma + 3.0,
       "raising the exposure brightens the picture (%.1f to %.1f)",
       plainLuma, brightLuma);

  VEProject *switchedOff = redProject(@"exposure", @"stops", 1.5);
  VEClip *offClip = [switchedOff.timeline.mainTrack.clips firstObject];
  offClip.effects[0].enabled = NO;
  PASS(fabs(VETestMeanLuminance(renderWith(switchedOff)) - plainLuma) < 0.5,
       "an effect that is switched off changes nothing");
  VEEffect *missing = [VEEffectCatalog freshEffectWithID: @"lut"];
  missing.filePath = @"/nowhere/look.cube";
  missing.enabled = NO;
  [offClip.effects addObject: missing];
  PASS([[VEClipFilters unreadableEffectFilesOfClip: offClip] count] == 0,
       "and its file is not missed");

  NSImage *darker = renderWith(redProject(@"exposure", @"stops", -1.5));
  PASS(VETestMeanLuminance(darker) < plainLuma - 3.0,
       "and lowering it darkens it (%.1f)", VETestMeanLuminance(darker));

  /* 2000 K against 12000 K: the warm one must carry more red over blue
   * than the cold one. */
  NSImage *warm = renderWith(redProject(@"temperature", @"kelvin", 2000.0));
  NSImage *cold = renderWith(redProject(@"temperature", @"kelvin", 12000.0));
  PASS(warm != nil && cold != nil,
       "a clip with a colour temperature renders");
  double warmRed = 0.0, warmBlue = 0.0, coldRed = 0.0, coldBlue = 0.0;
  meanColor(warm, &warmRed, &warmBlue);
  meanColor(cold, &coldRed, &coldBlue);
  PASS(warmRed - warmBlue > coldRed - coldBlue + 0.01,
       "a warmer temperature makes the picture warmer than a colder one "
       "(%.3f against %.3f)", warmRed - warmBlue, coldRed - coldBlue);

  /* Colour grading: the shadows, the middle and the highlights of each
   * channel, on one filter (SPEC 17 goes as far as basic colour; this is
   * what a grade needs beyond it). */
  {
    VEProject *graded = redProject(@"grade", @"gain-b", 2.0);
    NSImage *bluer = renderWith(graded);
    PASS(bluer != nil, "a graded clip renders");

    double plainRed = 0.0, plainBlue = 0.0, gradedRed = 0.0, gradedBlue = 0.0;
    meanColor(plain, &plainRed, &plainBlue);
    meanColor(bluer, &gradedRed, &gradedBlue);
    PASS(gradedBlue > plainBlue * 1.5,
         "lifting the blue gain puts blue into the picture (%.3f to %.3f)",
         plainBlue, gradedBlue);
    PASS(fabs(gradedRed - plainRed) < 0.1,
         "and leaves the other channels alone (%.3f to %.3f)",
         plainRed, gradedRed);

    /* Pulling a channel's gain down takes it out of the picture. */
    NSImage *darker = renderWith(redProject(@"grade", @"gain-r", 0.4));
    double darkRed = 0.0, darkBlue = 0.0;
    meanColor(darker, &darkRed, &darkBlue);
    PASS(darkRed < plainRed - 0.1,
         "and pulling the red gain down takes red out (%.3f to %.3f)",
         plainRed, darkRed);
  }

  /* A lookup table is a file of its own: what it says is what the
   * picture becomes. This one swaps red for blue. */
  {
    NSString *cube = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-lut-%d.cube", (int)getpid()]];
    NSMutableString *text = [NSMutableString string];
    [text appendString: @"TITLE \"swap red and blue\"\nLUT_3D_SIZE 2\n"];
    for (int b = 0; b < 2; b++)
      for (int g = 0; g < 2; g++)
        for (int r = 0; r < 2; r++)
          [text appendFormat: @"%d %d %d\n", b, g, r];
    [text writeToFile: cube atomically: YES
             encoding: NSUTF8StringEncoding error: NULL];

    VEProject *project = redProject(nil, nil, 0.0);
    VEClip *clip = [project.timeline.mainTrack.clips firstObject];
    VEEffect *lut = [VEEffectCatalog freshEffectWithID: @"lut"];
    lut.filePath = cube;
    [clip.effects addObject: lut];

    NSImage *swapped = renderWith(project);
    PASS(swapped != nil, "a clip with a lookup table renders");
    double swappedRed = 0.0, swappedBlue = 0.0;
    double plainRed = 0.0, plainBlue = 0.0;
    meanColor(plain, &plainRed, &plainBlue);
    meanColor(swapped, &swappedRed, &swappedBlue);
    PASS(swappedBlue > plainBlue + 0.2 && swappedRed < plainRed - 0.2,
         "and the table decides its colours (red %.2f to %.2f, "
         "blue %.2f to %.2f)", plainRed, swappedRed, plainBlue, swappedBlue);

    [[NSFileManager defaultManager] removeItemAtPath: cube error: NULL];
  }

  /* A shape mask keeps the picture inside the shape and lets what is
   * below show through everywhere else - here the black under the
   * storyline. */
  {
    VEProject *masked = redProject(@"mask", @"ellipse", 1.0);
    VEEffect *mask = [[[masked.timeline.mainTrack.clips firstObject] effects]
                       firstObject];
    [mask setNumber: 0.4 forParameterNamed: @"width"];
    [mask setNumber: 0.4 forParameterNamed: @"height"];
    NSImage *framed = renderWith(masked);
    PASS(framed != nil, "a masked clip renders");

    NSBitmapImageRep *rep =
      [NSBitmapImageRep imageRepWithData: [framed TIFFRepresentation]];
    NSColor *centre = [[rep colorAtX: [rep pixelsWide] / 2
                                   y: [rep pixelsHigh] / 2]
      colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    /* Inside the red part of the fixture (which is coloured only
     * between 0.15 and 0.85 across), but outside the ellipse. */
    NSColor *corner = [[rep colorAtX: [rep pixelsWide] / 4
                                   y: [rep pixelsHigh] / 8]
      colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    NSColor *unmaskedCorner = [[VETestBitmapOf(plain) ?: [NSBitmapImageRep
        imageRepWithData: [plain TIFFRepresentation]]
        colorAtX: [rep pixelsWide] / 4 y: [rep pixelsHigh] / 8]
      colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    PASS([unmaskedCorner redComponent] > 0.5,
         "without the mask that spot is red (%.2f)",
         [unmaskedCorner redComponent]);
    PASS([centre redComponent] > 0.5,
         "the picture is kept inside the shape (%.2f)", [centre redComponent]);
    PASS([corner redComponent] < 0.2,
         "and gone outside it (%.2f)", [corner redComponent]);
  }

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
