/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Sound and picture of an exported film belong together at the end of an
 * hour as they do at its beginning. Every minute of the source flashes
 * white and beeps at once; both are looked up in the file.
 *
 *   t_Engine_LongFilm [minutes]
 *
 * Without a number the film has two minutes, which finds a rate that is
 * off by a frame in the whole; 60 is the full hour.
 */

#import <AppKit/AppKit.h>

#import "Testing.h"
#import "../../Engine/VEExportTask.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

static NSString *output(NSString *command)
{
  FILE *pipe = popen([command UTF8String], "r");
  NSMutableData *data = [NSMutableData data];
  char buffer[4096];
  size_t n;
  while ((n = fread(buffer, 1, sizeof(buffer), pipe)) > 0)
    [data appendBytes: buffer length: n];
  pclose(pipe);
  return [[[NSString alloc] initWithData: data
             encoding: NSUTF8StringEncoding] autorelease];
}

/* When it first gets bright, and when it first gets loud, from a time on.
 * The decoder reads on from the start, so nothing depends on seeking. */
static double flash(NSString *path, double from)
{
  NSString *text = output([NSString stringWithFormat:
    @"ffmpeg -nostdin -v error -ss %.3f -t 4 -copyts -i '%@' -an -vf "
    @"signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=- "
    @"-f null - | awk '/pts_time/{split($0,a,\"pts_time:\");t=a[2]} "
    @"/YAVG/{split($0,b,\"=\"); if (b[2]>120) {print t; exit}}'",
    from, path]);
  return [text length] ? [text doubleValue] : -1.0;
}

static double beep(NSString *path, double from)
{
  NSString *text = output([NSString stringWithFormat:
    @"ffmpeg -nostdin -v error -ss %.3f -t 4 -copyts -i '%@' -vn -af "
    @"asetnsamples=48,astats=metadata=1:reset=1,ametadata=print:key="
    @"lavfi.astats.Overall.RMS_level:file=- -f null - "
    @"| awk '/pts_time/{split($0,a,\"pts_time:\");t=a[2]} "
    @"/RMS/{split($0,b,\"=\"); if (b[2]!=\"-inf\" && b[2]>-30) "
    @"{print t; exit}}'", from, path]);
  return [text length] ? [text doubleValue] : -1.0;
}

static void check(int minutes, double fps, NSString *source, double sourceRate,
                  int clips)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = fps;
  project.settings.width = 64;
  project.settings.height = 36;
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: source];
  asset.durationSeconds = minutes * 60.0;
  asset.framesPerSecond = sourceRate;
  asset.hasAudio = YES;
  asset.audioChannels = 2;
  [project addAsset: asset];
  NSMutableArray *all = [NSMutableArray array];
  for (int i = 0; i < clips; i++)
    {
      VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
      clip.sourceIn = minutes * 60.0 * i / clips;
      clip.sourceOut = minutes * 60.0 * (i + 1) / clips;
      [all addObject: clip];
    }
  [project.timeline appendClipsToMain: all];

  NSError *error = nil;
  NSDate *start = [NSDate date];
  NSString *file = VETestExport(project, @"long.mp4", @{
    VEExportVideoBitrateKey: @100, VETestTimeoutKey: @1200 }, &error);
  double took = -[start timeIntervalSinceNow];
  PASS(file != nil, "%d minutes at %.2f a second in %d parts are exported "
       "in %.0f s (%s)", minutes, fps, clips, took,
       error ? [[error localizedDescription] UTF8String] : "-");
  if (file == nil)
    return;
  for (int minute = 0; minute < minutes; minute += MAX(1, minutes - 1))
    {
      double expected = minute * 60.0 + 30.0;
      double seen = flash(file, expected - 2.0);
      double heard = beep(file, expected - 2.0);
      PASS(seen > 0.0 && heard > 0.0 && fabs(seen - heard) <= 1.0 / fps
           && fabs(seen - expected) <= 1.5 / fps,
           "in minute %d the flash is at %.3f and the beep at %.3f",
           minute + 1, seen, heard);
    }
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  int minutes = argc > 1 ? atoi(argv[1]) : 2;
  const char *rates[] = { "25", "30000/1001" };
  double values[] = { 25.0, 30000.0 / 1001.0 };
  for (int i = 0; i < 2; i++)
    {
      NSString *source = [VETestFixtureDir() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"flash%d.mp4", i]];
      VETestRunShell([NSString stringWithFormat:
        @"ffmpeg -nostdin -v error -y -f lavfi -i color=black:s=64x36:r=%s:"
        @"d=%d -f lavfi -i \"aevalsrc=0.5*sin(2000*PI*t)*between(mod(t\\,60)"
        @"\\,30\\,30.5):s=%d:d=%d\" -vf \"drawbox=t=fill:color=white:"
        @"enable='between(mod(t,60),30,30.5)'\" -c:v libx264 -preset "
        @"ultrafast -g 250 -c:a aac -ac 2 '%@'", rates[i], minutes * 60,
        i ? 44100 : 48000, minutes * 60, source]);
      check(minutes, 25.0, source, values[i], 1);
      check(minutes, i ? 29.97 : 30.0, source, values[i], minutes * 2);
    }
  VETestCleanupFixtures();
  [arp release];
  return 0;
}
