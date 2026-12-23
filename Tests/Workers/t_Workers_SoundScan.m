/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What is recognized in sounds that are made for it: something that goes
 * from buzzing to hissing like a voice, chords, noise and silence. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "NSTask+VELaunch.h"
#import "VESoundScan.h"
#import "VEToolLocator.h"
#import "VEWaveformStore.h"

#include <math.h>

static NSString *folder;

static NSString *Sound(NSString *name, NSString *arguments)
{
  NSString *path = [folder stringByAppendingPathComponent: name];
  NSTask *task = [[NSTask new] autorelease];
  [task setLaunchPath: @"/bin/sh"];
  [task setArguments: @[ @"-c",
    [NSString stringWithFormat: @"'%@' -nostdin -v error -y %@ '%@'",
      [VEToolLocator pathOfExecutable: @"ffmpeg"], arguments, path] ]];
  [task launchRegistered];
  [task waitUntilExit];
  if ([task terminationStatus] != 0)
    [NSException raise: NSInternalInconsistencyException
                format: @"no sound for the test: %@", name];
  return path;
}

static NSDictionary *Scan(NSString *path)
{
  NSError *error = nil;
  NSDictionary *found = [VESoundScan scanOfFile: path from: 0.0 to: 0.0
                                           task: nil error: &error];
  if (found == nil)
    NSLog(@"%@", error);
  return found;
}

static BOOL Near(id number, double value, double within)
{
  return number != nil && fabs([number doubleValue] - value) <= within;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  folder = [[NSTemporaryDirectory() stringByAppendingPathComponent:
    [[NSProcessInfo processInfo] globallyUniqueString]] retain];
  [[NSFileManager defaultManager] createDirectoryAtPath: folder
                            withIntermediateDirectories: YES attributes: nil
                                                  error: NULL];
  [VEWaveformStore setCacheBaseDirectory: folder];

  /* Syllables of a buzz and a hiss; "sentences" end at 4, 8.5 and 13 s and
   * are half a second apart, with the noise of a room under them. */
  NSString *voice = Sound(@"voice.wav", @"-f lavfi -i \"aevalsrc="
    @"'0.0006*(random(0)-0.5)+lt(mod(t,4.5),4)*("
    @"lt(mod(t,0.25),0.15)*0.9*pow(sin(PI*t*(120+4*sin(3*t))),40)"
    @"*sin(2*PI*t*700)"
    @"+gte(mod(t,0.25),0.15)*lt(mod(t,0.25),0.22)*0.15*(random(1)-0.5))'"
    @":s=48000:d=18\"");
  NSDictionary *found = Scan(voice);
  PASS([found[@"speech"] count] == 1 && [found[@"music"] count] == 0
       && [found[@"speech"][0][@"from"] doubleValue] < 0.5
       && [found[@"speech"][0][@"to"] doubleValue] > 17.0,
       "a voice: %s", [[found[@"speech"] description] UTF8String]);
  NSArray *breaks = found[@"breaks"];
  BOOL right = [breaks count] == 3;
  for (NSUInteger i = 0; right && i < 3; i++)
    right = Near(breaks[i][@"time"], 4.25 + i * 4.5, 0.2)
      && Near(breaks[i][@"from"], 4.0 + i * 4.5, 0.15)
      && Near(breaks[i][@"to"], 4.5 + i * 4.5, 0.15);
  PASS(right, "and the rests between its sentences, not between syllables: "
       "%s", [[breaks description] UTF8String]);

  NSString *music = Sound(@"music.wav", @"-f lavfi -i \"aevalsrc="
    @"'0.12*exp(-1.5*mod(t,0.5))*(sin(2*PI*t*262*(1+0.26*mod(floor(t),2)))"
    @"+sin(2*PI*t*330)+0.5*sin(2*PI*t*784)+0.4*sin(2*PI*t*1568))'"
    @":s=48000:d=12\"");
  found = Scan(music);
  PASS([found[@"music"] count] == 1 && [found[@"speech"] count] == 0,
       "chords are music: %s", [[found description] UTF8String]);
  PASS([found[@"breaks"] count] == 0, "without sentences");

  /* A chord that swells; from 6 to 9 s it is far too loud. */
  NSString *chord = @"-f lavfi -i \"aevalsrc="
    @"'0.15*(sin(2*PI*t*220)+sin(2*PI*t*277)+sin(2*PI*t*330))"
    @"*(0.7+0.3*sin(2*PI*t*2))*(1+%d*between(t,6,9))':s=48000:d=16\"";
  found = Scan(Sound(@"chord.wav",
                     [NSString stringWithFormat: chord, 0]));
  PASS([found[@"music"] count] == 1 && [found[@"speech"] count] == 0,
       "a chord is music");
  found = Scan(Sound(@"loud.wav", [NSString stringWithFormat: chord, 20]));
  PASS([found[@"speech"] count] == 0 && [found[@"breaks"] count] == 0
       && [found[@"clipping"] count] == 1,
       "distorted, it does not become speech: %s",
       [[found description] UTF8String]);

  found = Scan(Sound(@"rest.wav", @"-f lavfi -i "
    @"anoisesrc=c=pink:a=0.5:d=4 -f lavfi -i anoisesrc=c=pink:a=0.003:d=3 "
    @"-f lavfi -i anoisesrc=c=pink:a=0.5:d=4:seed=7 "
    @"-filter_complex concat=n=3:v=0:a=1"));
  PASS([found[@"silence"] count] == 1
       && Near(found[@"silence"][0][@"from"], 4.0, 0.05)
       && Near(found[@"silence"][0][@"to"], 7.0, 0.05),
       "silence against the noise of the room: %s",
       [[found[@"silence"] description] UTF8String]);
  PASS([found[@"speech"] count] == 0 && [found[@"music"] count] == 0,
       "noise is neither speech nor music");

  /* A tone of 1 kHz at -23 dB in both channels has -23 LUFS. */
  found = Scan(Sound(@"tone.wav", @"-f lavfi -i "
    @"\"aevalsrc='0.0707946*sin(2*PI*1000*t)|0.0707946*sin(2*PI*1000*t)'"
    @":s=48000:d=5\""));
  PASS(Near(found[@"loudness"], -23.0, 0.15)
       && Near(found[@"truePeak"], -23.0, 0.2), "loudness %s and peak %s",
       [[found[@"loudness"] description] UTF8String],
       [[found[@"truePeak"] description] UTF8String]);
  PASS([found[@"clipping"] count] == 0 && [found[@"music"] count] == 0,
       "a test tone is neither music nor clipped");
  found = Scan(Sound(@"clipped.wav", @"-f lavfi -i "
    @"\"aevalsrc='(0.3+3*between(t,2,3))*sin(2*PI*300*t)':s=48000:d=5\""));
  PASS([found[@"clipping"] count] == 1
       && Near(found[@"clipping"][0][@"from"], 2.0, 0.02)
       && Near(found[@"clipping"][0][@"to"], 3.0, 0.02), "clipping: %s",
       [[found[@"clipping"] description] UTF8String]);

  NSError *error = nil;
  PASS([VESoundScan scanOfFile: Sound(@"mute.mp4",
          @"-f lavfi -i testsrc=d=1 -pix_fmt yuv420p") from: 0.0 to: 0.0
          task: nil error: &error] == nil
       && [[error localizedDescription] length] > 0, "a film without sound");
  PASS([VESoundScan keptScanOfFile: voice from: 0.0 to: 0.0] != nil,
       "the answer is kept");
  found = [VESoundScan scanOfFile: voice from: 6.0 to: 12.0 task: nil
                            error: NULL];
  PASS(Near(found[@"from"], 6.0, 0.001) && Near(found[@"to"], 12.0, 0.05)
       && [found[@"breaks"] count] == 1
       && Near(found[@"breaks"][0][@"time"], 8.75, 0.2),
       "times of a part count from the beginning of the file: %s",
       [[found[@"breaks"] description] UTF8String]);

  found = [VESoundScan comparePicture: @{ @"from": @0, @"to": @20,
      @"stills": @[ @{ @"from": @2, @"to": @10 } ] }
    sound: @{ @"from": @0, @"to": @20,
      @"silence": @[ @{ @"from": @5, @"to": @7 },
                     @{ @"from": @12, @"to": @15 } ] }];
  PASS_EQUAL(found, (@{
    @"soundOverStill": @[ @{ @"from": @2, @"to": @5 },
                          @{ @"from": @7, @"to": @10 } ],
    @"pictureInSilence": @[ @{ @"from": @12, @"to": @15 } ],
    @"idle": @[ @{ @"from": @5, @"to": @7 } ] }),
    "what picture and sound tell together");

  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [arp release];
  return 0;
}
