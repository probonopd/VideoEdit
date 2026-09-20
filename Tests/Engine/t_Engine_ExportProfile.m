/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Exporting at a frame rate or frame size other than the project's: the
 * graph handed to melt has to carry the export's own profile, because
 * everything inside an MLT graph is counted in frames. A graph built at
 * 25 fps and encoded at 30 fps would play the film too fast. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Engine/VEMLTProbe.h"
#import "../../Engine/VEExportTask.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "VETestFixtures.h"

/* The number after name= in the first element that carries it. */
static double numberAfter(NSString *xml, NSString *name, NSUInteger from)
{
  NSRange search = NSMakeRange(from, xml.length - from);
  NSRange hit = [xml rangeOfString: name options: 0 range: search];
  if (hit.location == NSNotFound)
    return -1.0;
  NSUInteger start = NSMaxRange(hit);
  NSUInteger end = start;
  while (end < xml.length && [xml characterAtIndex: end] != '"')
    end++;
  return [xml substringWithRange: NSMakeRange(start, end - start)]
           .doubleValue;
}

static double profileFPS(NSString *xml)
{
  double num = numberAfter(xml, @"frame_rate_num=\"", 0);
  double den = numberAfter(xml, @"frame_rate_den=\"", 0);
  return den > 0.0 ? num / den : -1.0;
}

/* Frames of the storyline, from the entries of its playlist. */
static double storylineFrames(NSString *xml)
{
  NSRange list = [xml rangeOfString: @"<playlist id=\"playlist0\""];
  if (list.location == NSNotFound)
    return -1.0;
  NSRange end = [xml rangeOfString: @"</playlist>"
                           options: 0
                             range: NSMakeRange(list.location,
                                                xml.length - list.location)];
  NSString *body = [xml substringWithRange:
    NSMakeRange(list.location, NSMaxRange(end) - list.location)];

  double frames = 0.0;
  NSUInteger cursor = 0;
  while (YES)
    {
      NSRange entry = [body rangeOfString: @"<entry "
                                  options: 0
                                    range: NSMakeRange(cursor,
                                                       body.length - cursor)];
      if (entry.location == NSNotFound)
        break;
      double in = numberAfter(body, @"in=\"", entry.location);
      double out = numberAfter(body, @"out=\"", entry.location);
      if (in >= 0.0 && out >= in)
        frames += out - in + 1.0;
      cursor = NSMaxRange(entry);
    }
  return frames;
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
  [project addAsset: red];

  VEClip *clip = [VEClip clipWithAssetID: red.uniqueID];
  clip.sourceIn = 0.0;
  clip.sourceOut = 2.0;
  VEClip *second = [VEClip clipWithAssetID: red.uniqueID];
  second.sourceIn = 0.0;
  second.sourceOut = 2.0;
  [project.timeline appendClipsToMain: @[ clip, second ]];
  [clip release];
  [second release];

  NSError *error = nil;
  NSString *xml = [VEMLTEngine exportXMLStringForProject: project
                                                   width: 1280
                                                  height: 720
                                                     fps: 30.0
                                                   error: &error];
  PASS(xml != nil, "a graph for the export settings is built (%s)",
       error ? error.localizedDescription.UTF8String : "-");
  PASS(fabs(profileFPS(xml) - 30.0) < 0.001,
       "the graph runs at the frame rate the export asked for (%g)",
       profileFPS(xml));
  PASS([xml rangeOfString: @"width=\"1280\""].location != NSNotFound
       && [xml rangeOfString: @"height=\"720\""].location != NSNotFound,
       "and at its frame size");

  /* The film keeps its length: two two-second clips stay four seconds,
   * which is 120 frames at 30 per second and would be 100 at 25. */
  PASS(fabs(storylineFrames(xml) - 120.0) < 2.0,
       "and is still four seconds long (%g frames)", storylineFrames(xml));

  /* The project itself is untouched by the export. */
  PASS(project.settings.fps == 25.0 && project.settings.width == 640,
       "the project keeps its own settings");

  NSString *same = [VEMLTEngine exportXMLStringForProject: project
                                                    width: 640
                                                   height: 360
                                                      fps: 25.0
                                                    error: NULL];
  PASS(same != nil && fabs(profileFPS(same) - 25.0) < 0.001
       && fabs(storylineFrames(same) - 100.0) < 2.0,
       "an export at the project's own rate keeps it (%g fps, %g frames)",
       profileFPS(same), storylineFrames(same));

  /* And the file that melt writes really has that frame rate. */
  NSString *outPath = [NSTemporaryDirectory()
    stringByAppendingPathComponent: @"t_Engine_ExportProfile.mp4"];
  [[NSFileManager defaultManager] removeItemAtPath: outPath error: NULL];
  __block BOOL done = NO;
  __block NSError *exportError = nil;
  VEExportTask *task =
    [[VEExportTask alloc]
        initWithXMLString: xml
                outputURL: [NSURL fileURLWithPath: outPath]
                 settings: @{ VEExportWidthKey: @1280,
                              VEExportHeightKey: @720,
                              VEExportFPSKey: @30,
                              VEExportCodecKey: @(VEExportCodecH264),
                              VEExportVideoBitrateKey: @2000,
                              VEExportFormatKey: @"mp4" }];
  task.completionHandler = ^(NSURL *url, NSError *taskError) {
    (void)url;
    exportError = [taskError retain];
    done = YES;
  };
  [task start];
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 180.0];
  while (!done && [deadline timeIntervalSinceNow] > 0.0)
    [[NSRunLoop currentRunLoop]
      runMode: NSDefaultRunLoopMode
      beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
  PASS(done && exportError == nil, "the export runs through (%s)",
       exportError ? exportError.localizedDescription.UTF8String : "-");

  VEMediaAsset *rendered = [VEMediaAsset new];
  PASS([VEMLTProbe probeFileAtURL: [NSURL fileURLWithPath: outPath]
                        intoAsset: rendered
                            error: NULL],
       "the exported file can be opened");
  PASS(fabs(rendered.framesPerSecond - 30.0) < 0.1,
       "and was written at 30 frames per second (%g)",
       rendered.framesPerSecond);
  PASS(fabs(rendered.durationSeconds - 4.0) < 0.3,
       "and is four seconds long (%g)", rendered.durationSeconds);
  PASS(rendered.width == 1280 && rendered.height == 720,
       "at the frame size that was asked for (%dx%d)",
       rendered.width, rendered.height);
  [rendered release];
  [exportError release];
  [task release];
  [[NSFileManager defaultManager] removeItemAtPath: outPath error: NULL];

  [project release];
  [red release];
  VETestCleanupFixtures();
  [arp release];
  return 0;
}
