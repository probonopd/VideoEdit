/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* mltXMLString contract: after synchronize the engine serializes a graph
 * that contains one producer per clip plus the background producer, and
 * carries the project profile (fps and resolution). */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "VETestFixtures.h"

static NSInteger occurrencesOf(NSString *haystack, NSString *needle)
{
  NSInteger count = 0;
  NSRange range = NSMakeRange(0, haystack.length);
  while (range.length > 0)
    {
      NSRange hit = [haystack rangeOfString: needle options: 0
                                      range: range];
      if (hit.location == NSNotFound)
        break;
      count++;
      range.location = hit.location + hit.length;
      range.length = haystack.length - range.location;
    }
  return count;
}

static double profileAttribute(NSString *xml, NSString *name)
{
  NSRange marker = [xml rangeOfString: name];
  if (marker.location == NSNotFound)
    return -1.0;
  NSRange digits =
    [xml rangeOfCharacterFromSet:
                [NSCharacterSet decimalDigitCharacterSet]
                     options: 0
                       range: NSMakeRange(NSMaxRange(marker),
                                          xml.length
                                            - NSMaxRange(marker))];
  if (digits.location == NSNotFound)
    return -1.0;
  NSUInteger end = NSMaxRange(digits);
  while (end < xml.length
         && [xml characterAtIndex: end] >= '0'
         && [xml characterAtIndex: end] <= '9')
    end++;
  return [xml substringWithRange:
                 NSMakeRange(digits.location, end - digits.location)]
           .doubleValue;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 640;
  settings.height = 360;

  VEProject *project = [VEProject new];
  project.settings = settings;

  VEMediaAsset *red = [VEMediaAsset new];
  red.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  VEMediaAsset *blue = [VEMediaAsset new];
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

  VEMLTEngine *engine = [VEMLTEngine new];
  NSError *error = nil;
  PASS([engine synchronizeWithProject: project error: &error] == YES,
       "%s (%s)", "synchronize succeeds",
       error ? error.localizedDescription.UTF8String : "-");

  NSString *xml = engine.mltXMLString;
  PASS(xml.length > 0, "%s", "mltXMLString is non-empty");

  /* Two clip producers plus the guaranteed background producer. */
  NSInteger producers = occurrencesOf(xml, @"<producer");
  PASS(producers >= 3,
       "%s (%ld)", "at least clips+background producers serialized",
       (long) producers);

  PASS([xml rangeOfString: @"width=\"640\""].location != NSNotFound,
       "%s", "profile width present");
  PASS([xml rangeOfString: @"height=\"360\""].location != NSNotFound,
       "%s", "profile height present");
  /* The engine stores the frame rate as an arbitrary equivalent
   * fraction, so assert the ratio rather than one spelling of it. */
  double fpsNum = profileAttribute(xml, @"frame_rate_num=");
  double fpsDen = profileAttribute(xml, @"frame_rate_den=");
  PASS(fpsNum > 0 && fpsDen > 0 && fpsNum / fpsDen > 24.9
         && fpsNum / fpsDen < 25.1,
       "%s (%.0f/%.0f)", "profile carries the project frame rate",
       fpsNum, fpsDen);

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
