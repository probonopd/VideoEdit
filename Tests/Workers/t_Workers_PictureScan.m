/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What is recognized in pictures whose contents are known, and that nothing
 * is claimed where nothing of the kind happens. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "NSTask+VELaunch.h"
#import "VEBackgroundTask.h"
#import "VEPictureScan.h"
#import "VEToolLocator.h"
#import "VEWaveformStore.h"

#include <math.h>
#include <sys/time.h>

static NSString *folder;

static NSString *Film(NSString *name, NSString *arguments)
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
                format: @"no film for the test: %@", name];
  return path;
}

static NSDictionary *Scan(NSString *path, VEScanDepth depth)
{
  NSError *error = nil;
  NSDictionary *found = [VEPictureScan scanOfFile: path from: 0.0 to: 0.0
                                            depth: depth task: nil
                                            error: &error];
  if (found == nil)
    NSLog(@"%@", error);
  return found;
}

static BOOL Near(id number, double value, double within)
{
  return number != nil && fabs([number doubleValue] - value) <= within;
}

static double Now(void)
{
  struct timeval now;
  gettimeofday(&now, NULL);
  return now.tv_sec + now.tv_usec / 1e6;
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

  /* Three views with the noise of a camera, cut at 4 and 7 s, then black
   * from 10 to 12 s. The keyframes stand where the encoder likes. */
  NSString *views = @"-f lavfi -i mandelbrot=s=640x360:r=25:start_scale=1 "
    @"-f lavfi -i testsrc2=s=640x360:r=25 "
    @"-f lavfi -i gradients=s=640x360:r=25:c0=navy:c1=orange:seed=3 "
    @"-f lavfi -i color=black:s=640x360:r=25 "
    @"-filter_complex '[0]trim=0:4[a];[1]trim=0:3,hue=s=0.4[b];"
    @"[2]trim=0:3[c];[3]trim=0:2[d];"
    @"[a][b][c]concat=n=3,noise=alls=14:allf=t+u,format=yuv420p[e];"
    @"[d]format=yuv420p[d2];[e][d2]concat=n=2' "
    @"-c:v libx264 -preset veryfast -crf 24";
  NSString *film = Film(@"cuts.mp4", views);
  for (VEScanDepth depth = VEScanQuick; depth <= VEScanExact; depth++)
    {
      NSDictionary *found = Scan(film, depth);
      const char *name = [VEScanDepthName(depth) UTF8String];
      PASS([found[@"looksLike"][@"kind"] isEqual: @"camera"],
           "%s: noise means a camera", name);
      BOOL first = NO, second = NO, others = NO;
      for (NSDictionary *cut in found[@"cuts"])
        {
          double within = [cut[@"within"] doubleValue] + 0.021;
          if (Near(cut[@"time"], 4.0, within))
            first = YES;
          else if (Near(cut[@"time"], 7.0, within))
            second = YES;
          else if (!Near(cut[@"time"], 10.0, within))
            others = YES;
        }
      PASS(!others, "%s: no other cuts than those there are", name);
      if (depth == VEScanQuick)
        {
          /* Between the keyframes it did not look, and says so. */
          double unseen = [[found[@"coarse"] lastObject][1] doubleValue];
          PASS(first && (second || unseen > 7.0),
               "quick: a cut is found or may be missing");
          continue;
        }
      PASS(first && second, "%s: the cuts: %s", name,
           [[found[@"cuts"] description] UTF8String]);
      PASS([found[@"black"] count] == 1
           && Near(found[@"black"][0][@"from"], 10.0, 0.05)
           && Near(found[@"black"][0][@"to"], 12.0, 0.05),
           "%s: the black part", name);
    }
  NSDictionary *exact = Scan(film, VEScanExact);
  PASS(Near(exact[@"cuts"][0][@"within"], 0.0, 0.0)
       && [exact[@"cuts"][0][@"frame"] intValue] == 100,
       "exact names the frame");
  PASS([exact[@"coarse"] count] == 0, "exact looks at everything");

  /* The camera turns over a landscape that is made of noise and never cuts;
   * then the picture trembles. */
  NSString *land = Film(@"land.png", @"-f lavfi -i "
    @"nullsrc=s=240x60,geq=lum='random(1)*220':cb=128:cr=128 "
    @"-vf gblur=sigma=1.2,scale=1920:480:flags=bicubic -frames:v 1");
  film = Film(@"turn.mp4", [NSString stringWithFormat: @"-loop 1 -r 25 "
    @"-i '%@' -vf \"crop=640:360:'if(lt(t,6),t*130,780+10*sin(t*23)"
    @"+7*sin(t*37))':'if(lt(t,6),60,60+8*sin(t*29))',"
    @"noise=alls=8:allf=t+u\" -t 12 -c:v libx264 -preset veryfast "
    @"-crf 26 -g 250 -pix_fmt yuv420p", land]);
  for (VEScanDepth depth = VEScanQuick; depth <= VEScanExact; depth++)
    {
      NSDictionary *found = Scan(film, depth);
      PASS(found != nil && [found[@"cuts"] count] == 0
           && [found[@"stills"] count] == 0
           && [found[@"dissolves"] count] == 0, "%s: a turn is neither a cut "
           "nor a stand-still", [VEScanDepthName(depth) UTF8String]);
    }

  /* One film in two encodings gives the same answers: it moves, freezes for
   * three seconds, moves on, trembles, and dissolves. */
  for (int encoding = 0; encoding < 2; encoding++)
    {
      film = Film([NSString stringWithFormat: @"same%d.mp4", encoding],
        [NSString stringWithFormat: @"-f lavfi -i testsrc2=s=640x360:r=25 "
        @"-loop 1 -r 25 -i '%@' -f lavfi -i mandelbrot=s=640x360:r=25 "
        @"-filter_complex '[0]trim=0:8,setpts=PTS-STARTPTS,"
        @"hue=h=120,split=3[a][b][c];"
        @"[a]trim=0:3[a2];[b]trim=3:3.03,loop=74:1:0,setpts=N/25/TB[b2];"
        @"[c]trim=6:8,setpts=PTS-STARTPTS[c2];"
        @"[1]trim=0:7,crop=640:360:600+10*sin(t*23)+7*sin(t*37)"
        @":60+8*sin(t*29),settb=1/25,fps=25[d];"
        @"[2]trim=0:5,settb=1/25,fps=25[e];"
        @"[d][e]xfade=duration=1.6:offset=5[f];"
        @"[a2][b2][c2][f]concat=n=4,format=yuv420p' "
        @"-c:v libx264 -preset veryfast -crf 23 %@", land,
        encoding == 0 ? @"" : @"-x264-params scenecut=0:keyint=75"]);
      NSDictionary *found = Scan(film, VEScanExact);
      PASS([found[@"stills"] count] == 1
           && Near(found[@"stills"][0][@"from"], 3.0, 0.09)
           && Near(found[@"stills"][0][@"to"], 6.0, 0.09),
           "encoding %d: frozen among movement: %s", encoding,
           [[found[@"stills"] description] UTF8String]);
      PASS([found[@"cuts"] count] == 1
           && Near(found[@"cuts"][0][@"time"], 8.0, 0.09),
           "encoding %d: the cut and not the dissolve", encoding);
      PASS([found[@"dissolves"] count] == 1
           && [found[@"dissolves"][0][@"from"] doubleValue] < 13.8
           && [found[@"dissolves"][0][@"to"] doubleValue] > 13.8,
           "encoding %d: the dissolve", encoding);
      PASS([found[@"camera"] count] == 1
           && [found[@"camera"][0][@"what"] isEqual: @"shake"]
           && [found[@"camera"][0][@"from"] doubleValue] < 9.5
           && [found[@"camera"][0][@"to"] doubleValue] > 11.0,
           "encoding %d: the trembling: %s", encoding,
           [[found[@"camera"] description] UTF8String]);
    }

  /* The screen: a cursor blinks all the time, a window opens at 4 s and
   * closes at 9 s, and letters are added one by one from 12 to 15 s. */
  NSString *screen = @"-f lavfi -i color=white:s=1280x720:r=30 -vf \""
    @"drawbox=0:0:1280:30:c=gray:t=fill,"
    @"drawbox=60:100:2:14:c=black:t=fill:enable='lt(mod(t,1),0.5)',"
    @"drawbox=500:200:400:300:c=black:t=2:enable='between(t,4,8.99)',"
    @"drawbox=502:202:396:296:c=silver:t=fill:enable='between(t,4,8.99)',"
    @"drawbox=520:240:200:12:c=black:t=fill:enable='between(t,4,8.99)'";
  for (int i = 0; i < 20; i++)
    screen = [screen stringByAppendingFormat:
      @",drawbox=%d:400:%d:12:c=black:t=fill:enable='gte(t,%.2f)'",
      200 + i * 11, i % 5 == 4 ? 1 : 7, 12.0 + i * 0.15];
  film = Film(@"screen.mkv", [screen stringByAppendingString:
    @"\" -t 18 -c:v libx264 -preset ultrafast -crf 18 -g 60 "
    @"-pix_fmt yuv420p"]);
  NSDictionary *found = Scan(film, VEScanNormal);
  PASS([found[@"looksLike"][@"kind"] isEqual: @"screen"],
       "even areas mean a screen");
  NSArray *windows = found[@"windows"];
  PASS([windows count] == 2 && Near(windows[0][@"time"], 4.0, 0.05)
       && [windows[0][@"what"] isEqual: @"appears"]
       && Near(windows[1][@"time"], 9.0, 0.05)
       && [windows[1][@"what"] isEqual: @"goes"],
       "the window opens and closes: %s", [[windows description] UTF8String]);
  if ([windows count] > 0)
    {
      NSArray *area = windows[0][@"area"];
      PASS(Near(area[0], 500 / 1280.0, 0.02) && Near(area[1], 200 / 720.0, 0.03)
           && Near(area[2], 400 / 1280.0, 0.03)
           && Near(area[3], 300 / 720.0, 0.04), "and where it is");
    }
  PASS([found[@"typing"] count] == 1
       && Near(found[@"typing"][0][@"from"], 12.0, 0.3)
       && Near(found[@"typing"][0][@"to"], 14.85, 0.3),
       "something is typed: %s", [[found[@"typing"] description] UTF8String]);
  PASS([found[@"cuts"] count] == 0 && [found[@"scrolling"] count] == 0,
       "nothing else");
  BOOL still = NO;
  for (NSDictionary *range in found[@"stills"])
    still = still || ([range[@"from"] doubleValue] < 9.1
                      && [range[@"to"] doubleValue] > 11.9);
  PASS(still, "a blinking cursor is a stand-still");

  /* A part, what is kept, and what cannot be read. */
  PASS([VEPictureScan keptScanOfFile: film from: 0.0 to: 0.0
                               depth: VEScanNormal] != nil
       && [VEPictureScan keptScanOfFile: film from: 3.0 to: 6.0
                                  depth: VEScanNormal] == nil,
       "an answer is kept for its question");
  found = [VEPictureScan scanOfFile: film from: 3.0 to: 6.0
                              depth: VEScanNormal task: nil error: NULL];
  PASS([found[@"windows"] count] == 1
       && Near(found[@"windows"][0][@"time"], 4.0, 0.05),
       "times of a part count from the beginning of the file");
  NSError *error = nil;
  PASS([VEPictureScan scanOfFile: Film(@"tone.wav",
          @"-f lavfi -i sine=440:d=1") from: 0.0 to: 0.0 depth: VEScanQuick
          task: nil error: &error] == nil
       && [[error localizedDescription] length] > 0,
       "a tone has no picture");

  /* Cancelling while it works. */
  VEBackgroundTask *task = [[[VEBackgroundTask alloc] init] autorelease];
  [task performSelectorInBackground: @selector(cancel) withObject: nil];
  double before = Now();
  error = nil;
  PASS([VEPictureScan scanOfFile: Film(@"again.mp4", views) from: 0.0 to: 0.0
          depth: VEScanExact task: task error: &error] == nil
       && error == nil && Now() - before < 20.0,
       "cancelled, there is neither an answer nor an error");

  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [arp release];
  return 0;
}
