/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Matching the colors of two shots and setting the white balance: measured
 * in the film, since that is where it has to be right. */

#import <Foundation/Foundation.h>
#include <math.h>
#import "Testing.h"
#import "../../Engine/VEColorSample.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEEffect.h"
#import "../../Model/VEEffectCatalog.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "VETestFixtures.h"

static VEProject *project;

static VEClip *add(NSString *path)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.durationSeconds = 4.0;
  asset.width = 320;
  asset.height = 180;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = 2.0;
  [project.timeline appendClipsToMain: @[ clip ]];
  return clip;
}

static VEEffect *effect(NSString *effectID, NSDictionary *values)
{
  VEEffect *made = [VEEffectCatalog freshEffectWithID: effectID];
  for (NSString *name in values)
    [made setNumber: [values[name] doubleValue] forParameterNamed: name];
  return [made autorelease];
}

/* The largest difference of the two in any channel, at five places. */
static double apart(VEColorSample *a, VEColorSample *b)
{
  double most = 0.0;
  for (int c = 0; c < 3; c++)
    for (double part = 0.1; part < 0.95; part += 0.2)
      most = MAX(most, fabs([a valueBelowWhichIs: part inChannel: c]
                            - [b valueBelowWhichIs: part inChannel: c]));
  return most;
}

static VEColorSample *whole(VEClip *clip, BOOL withoutGrade)
{
  return [VEColorSample sampleOfClip: clip inProject: project
                               times: @[ @1.0 ]
                                area: NSMakeRect(0.0, 0.0, 1.0, 1.0)
                        withoutGrade: withoutGrade];
}

static void checkMatch(const char *what, NSDictionary *spoiled)
{
  project = [[VEProject new] autorelease];
  VEClip *good = add(VETestShakyMP4());
  VEClip *bad = add(VETestShakyMP4());
  /* The faults are effects here, and the match comes on top of them. */
  for (NSString *effectID in spoiled)
    [bad.effects addObject: effect(effectID, spoiled[effectID])];
  VEColorSample *wanted = [VEColorSample sampleOfClip: good
                                            inProject: project
                                         withoutGrade: NO];
  VEColorSample *before = [VEColorSample sampleOfClip: bad
                                            inProject: project
                                         withoutGrade: YES];
  [bad.effects addObject: effect(@"grade", [before gradeToMatch: wanted])];
  double distance = apart(whole(good, NO), whole(bad, YES));
  double left = apart(whole(good, NO), whole(bad, NO));
  PASS(distance > 0.12 && left < 0.4 * distance && left < 0.1,
       "%s: a match brings %.2f down to %.2f", what, distance, left);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  checkMatch("dark", @{ @"exposure": @{ @"stops": @(-1.0) } });
  checkMatch("orange", @{ @"temperature": @{ @"kelvin": @3500.0 } });
  checkMatch("orange, dark and flat", @{
    @"exposure": @{ @"stops": @(-0.7) },
    @"temperature": @{ @"kelvin": @4500.0 },
    @"contrast": @{ @"level": @0.8 } });

  project = [[VEProject new] autorelease];
  VEClip *same = add(VETestGreyMP4());
  VEColorSample *sample = whole(same, NO);
  NSDictionary *nothing = [sample gradeToMatch: sample];
  PASS(fabs([nothing[@"gain-r"] doubleValue] - 1.0) < 0.02
       && fabs([nothing[@"gamma-g"] doubleValue] - 1.0) < 0.02
       && fabs([nothing[@"lift-b"] doubleValue]) < 0.02,
       "a picture that matches is left alone");

  /* White balance: grey in the light of a lamp. */
  [same.effects addObject: effect(@"temperature", @{ @"kelvin": @3500.0 })];
  sample = whole(same, NO);
  double red = [sample meanOfChannel: 0], blue = [sample meanOfChannel: 2];
  VEEffect *grade = effect(@"grade", @{ @"gamma-b": @1.4, @"gain-g": @0.9 });
  [same.effects addObject: grade];
  NSDictionary *gains =
    [whole(same, NO) gainsToNeutralFromGrade: grade.params];
  for (NSString *name in gains)
    [grade setNumber: [gains[name] doubleValue] forParameterNamed: name];
  sample = whole(same, NO);
  PASS(red > blue + 0.1
       && fabs([sample meanOfChannel: 0] - [sample meanOfChannel: 2]) < 0.015
       && fabs([sample meanOfChannel: 1] - [sample meanOfChannel: 2]) < 0.015,
       "what was orange is grey (%.2f %.2f %.2f), also on top of a grade",
       [sample meanOfChannel: 0], [sample meanOfChannel: 1],
       [sample meanOfChannel: 2]);

  VEClip *corners = add(VETestCornersMP4());
  sample = [VEColorSample sampleOfClip: corners inProject: project
                                 times: @[ @0.5 ]
                                  area: NSMakeRect(0.6, 0.1, 0.2, 0.2)
                          withoutGrade: NO];
  PASS([sample meanOfChannel: 1] > 0.9 && [sample meanOfChannel: 0] < 0.1,
       "an area is one of the picture");
  PASS([sample gainsToNeutralFromGrade: @{}] == nil,
       "a color that is all green says nothing about the light");
  VEClip *gone = add(@"/no/such/file.mp4");
  PASS([VEColorSample sampleOfClip: gone inProject: project
                        withoutGrade: NO] == nil,
       "missing media has no colors");
  VETestCleanupFixtures();
  [arp release];
  return 0;
}
