/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Looking through real media: clicks and waiting of a recording, and the
 * shot list of a film whose truth is known, in seconds of the film. */

#import "VEReadingTest.h"
#import "Testing.h"

#import "VETestFixtures.h"

#include <math.h>
#include <stdlib.h>

static NSDictionary *Unfinished(VideoDocument *document, NSString *what)
{
  NSError *error = nil;
  for (NSDictionary *entry in
         VEReading(document, @"describe", nil, &error)[@"unfinished"])
    if ([entry[@"what"] isEqual: what])
      return entry;
  return nil;
}

static BOOL Near(id number, double value, double within)
{
  return number != nil && fabs([number doubleValue] - value) <= within;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  VideoDocument *document = VEReadingDocument();
  VEProject *project = document.project;
  project.settings.width = 640;
  project.settings.height = 400;

  /* Twenty seconds in which only a window opens at 10 s, and a tone from 12
   * to 14 s in the file of the computer's sound. */
  NSString *moment = @"2026-01-31 12-34-56";
  NSString *(^path)(NSString *) = ^(NSString *format) {
    return [VETestFixtureDir() stringByAppendingPathComponent:
             [NSString stringWithFormat: format, moment]];
  };
  NSString *picture = path(@"Screen Recording %@.mkv");
  NSString *sound = path(@"Computer Sound %@.mka");
  VETestRunShell([NSString stringWithFormat: @"ffmpeg -v error -y -f lavfi -i "
    @"color=white:s=640x400:r=30:d=20 -f lavfi -i sine=440:r=48000:d=20 "
    @"-map 0 -vf \"drawbox=x=300:y=50:w=200:h=200:c=gray:t=fill:"
    @"enable='gte(t,10)'\" -c:v libx264 -preset ultrafast '%@' "
    @"-map 1 -af \"volume=8:enable='between(t,12,14)',"
    @"volume=0:enable='not(between(t,12,14))'\" -c:a flac '%@'",
    picture, sound]);
  /* The last line is what a file must never have: it stays in. */
  [@"VideoEdit-Events 1 640 400\n9.5 click 0 1 160 100\n"
    @"15.0 key 8 s\n16.0 click 0 1 600 380\n17.0 key 0 q\n"
    writeToFile: path(@"Screen Recording %@.events") atomically: YES
       encoding: NSUTF8StringEncoding error: NULL];

  VEMediaAsset *video = VEReadingAsset(document, picture, VEMediaTypeVideo,
                                       20.0, 640, 400);
  video.hasAudio = NO;
  VEMediaAsset *tone = VEReadingAsset(document, sound, VEMediaTypeAudio,
                                      20.0, 0, 0);
  VEClip *clip = VEReadingClip(document, video, VETrackKindMain, 0, 2, 20);
  VEReadingClip(document, tone, VETrackKindMusic, 0, 2, 20);

  NSError *error = nil;
  NSDictionary *found = VEReading(document, @"analyze",
                                  @{ @"what": @"clicks" }, &error);
  printf("clicks: %s\n", [VEAgentJSONString(found) UTF8String]);
  PASS([found[@"clicks"] count] == 2
       && Near(found[@"clicks"][0][@"time"], 7.5, 0.001)
       && Near(found[@"clicks"][0][@"x"], 0.25, 0.001)
       && Near(found[@"clicks"][0][@"y"], 0.25, 0.001),
       "clicks have times of the film and places in its frame");
  PASS([found[@"shortcuts"] count] == 1
       && [found[@"shortcuts"][0][@"keys"] isEqual: @"Command-s"],
       "shortcuts are told, and never what was typed");

  found = VEReading(document, @"analyze",
                    @{ @"what": @"waiting", @"clip": clip.uniqueID }, &error);
  printf("waiting: %s, longest pause %.3f s\n",
         [VEAgentJSONString(found) UTF8String], VEReadingLongestPause());
  NSArray *ranges = found[@"clips"][0][@"ranges"];
  PASS([ranges count] == 1 && Near(ranges[0][0], 0.5, 0.3)
       && Near(ranges[0][1], 6.5, 0.3),
       "waiting ends before the click and does not begin where a tone is");
  clip.speed = 2.0;
  found = VEReading(document, @"analyze", @{ @"what": @"clicks" }, &error);
  PASS(Near(found[@"clicks"][0][@"time"], 3.75, 0.001),
       "at double speed everything comes earlier");
  clip.speed = 1.0;

  found = VEReading(document, @"analyze", @{}, &error);
  printf("shots: %s %s\n", [VEAgentJSONString(found ?: @{}) UTF8String],
         [[error localizedDescription] UTF8String] ?: "");
  NSDictionary *shot = found[@"clips"][0];
  PASS([shot[@"clip"] isEqual: clip.uniqueID] && shot[@"unreadable"] == nil,
       "the shot list has the clip");
  NSString *happens = [shot[@"happens"] description];
  PASS([happens containsString: @"nothing moves and nothing is heard"],
       "and says where nothing happens");
  PASS([shot[@"heard"] containsString: @"silence"],
       "and what is heard: %s", [shot[@"heard"] UTF8String]);
  PASS(VEReadingLongestPause() < 0.25, "the main thread was held for %.3f s",
       VEReadingLongestPause());
  for (NSString *kind in @[ @"picture", @"sound" ])
    {
      found = VEReading(document, @"analyze", @{ @"what": kind }, &error);
      printf("%s: %s\n", [kind UTF8String],
             [VEAgentJSONString(found ?: @{}) UTF8String]);
      PASS([found[@"clips"] count] == 1, "everything about the %s",
           [kind UTF8String]);
    }

  PASS([VEReadingError(document, @"analyze", @{ @"clip": @"x" }) code]
         == VEAgentErrorParameters
       && [VEReadingError(document, @"analyze",
             @{ @"clip": clip.uniqueID, @"from": @18.5 }) code]
         == VEAgentErrorParameters,
       "only what is in the film can be looked at");
  [clip replaceSourceWithAssetID: VEReadingAsset(document, VETestToneMP4(),
    VEMediaTypeVideo, 4.0, 320, 180).uniqueID];
  PASS([VEReadingError(document, @"analyze", @{ @"what": @"clicks" }) code]
         == VEAgentErrorOperation, "no clicks without a recording");

  /* A film that has black in the middle and a sound that stops. */
  NSString *dark =
    [VETestFixtureDir() stringByAppendingPathComponent: @"dark.mp4"];
  VETestRunShell([NSString stringWithFormat: @"ffmpeg -v error -y -f lavfi -i "
    @"testsrc=s=320x180:r=30:d=12 -f lavfi -i sine=440:r=48000:d=12 "
    @"-vf \"drawbox=t=fill:c=black:enable='between(t,4,6)'\" "
    @"-af \"volume=6,volume=0:enable='between(t,7,10.5)'\" "
    @"-c:v libx264 -preset ultrafast -pix_fmt yuv420p -c:a aac '%@'", dark]);
  VEMediaAsset *night = VEReadingAsset(document, dark, VEMediaTypeVideo,
                                       12.0, 320, 180);
  VEClip *shown = VEReadingClip(document, night, VETrackKindMain, 0, 0, 12);
  PASS(Unfinished(document, @"blackPicture") == nil
       && Unfinished(document, @"pictureNotMeasured") != nil,
       "what was not looked at is said to be unknown");
  VEReading(document, @"analyze", @{ @"clip": shown.uniqueID }, &error);
  NSDictionary *black = Unfinished(document, @"blackPicture");
  double start = shown.timelineStart;
  printf("black: %s, silent: %s\n",
         [[black description] UTF8String],
         [[Unfinished(document, @"nothingHeard") description] UTF8String]);
  PASS([black[@"clip"] isEqual: shown.uniqueID]
       && Near(black[@"from"], start + 4, 0.3)
       && Near(black[@"to"], start + 6, 0.3),
       "a black stretch in a clip is unfinished");
  NSDictionary *mute = Unfinished(document, @"nothingHeard");
  PASS(Near(mute[@"to"], start + 10.5, 0.3)
       || Near(mute[@"from"], start + 7, 0.3),
       "so is a stretch without sound");
  VEReadingEnd(document);
  [arp release];
  return 0;
}
