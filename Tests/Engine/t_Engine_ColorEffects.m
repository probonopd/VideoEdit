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
#import "../../Model/VEClip.h"
#import "../../Model/VEEffect.h"
#import "../../Model/VEEffectCatalog.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VETimeline.h"
#import "VETestFixtures.h"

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

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
