/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A proxy stands in for a film while editing. Switching between the two
 * must show the same picture at the same place and play the same sound,
 * whatever the film is like: a changing frame rate, turned by a note in
 * its file, pixels that are not square, full range colours. The export
 * and a still frame never take the proxy: that is checked with a proxy
 * that shows something else than its film.
 */

#import <AppKit/AppKit.h>

#include <sys/resource.h>

#import "Testing.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "../../Workers/VEProxyGenerator.h"
#import "../../Workers/VEProxyManager.h"
#import "../../Workers/VEWaveformStore.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"
#include <unistd.h>

static NSString *made(NSString *name, NSString *arguments)
{
  NSString *path = [VETestFixtureDir() stringByAppendingPathComponent: name];
  if (!VETestRunShell([NSString stringWithFormat:
        @"ffmpeg -nostdin -v error -y %@ '%@'", arguments, path]))
    [NSException raise: NSGenericException format: @"no fixture %@", name];
  return path;
}

/* A bar that moves six pixels with every picture says which picture of
 * the film is shown; the sound rises in pitch, so that a shift is heard. */
static NSString * const kBar =
  @"color=black:s=1280x720:r=30:d=6[b];color=white:s=40x720:r=30:d=6[w];"
  @"[b][w]overlay=x=n*6";
static NSString * const kSweep =
  @"-f lavfi -i \"aevalsrc='0.5*sin(2*PI*(200+300*t)*t)':d=6:s=48000\"";

static VEProject *filmOf(NSString *path, int width, int height,
                         double seconds, double rate, NSString *sound,
                         VEClip **clipOut)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = 1280;
  project.settings.height = 720;
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.mediaType = VEMediaTypeVideo;
  asset.durationSeconds = seconds;
  asset.width = width;
  asset.height = height;
  asset.framesPerSecond = rate;
  asset.hasAudio = sound != nil;
  if (sound != nil)
    {
      asset.audioSampleRate = 48000;
      asset.audioChannels = 1;
      asset.metadata = @{ @"audio_codec": sound };
    }
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = seconds;
  [project.timeline appendClipsToMain: @[ clip ]];
  if (clipOut)
    *clipOut = clip;
  return project;
}

static BOOL makeProxy(VEProject *project)
{
  VEMediaAsset *asset = [project.assets firstObject];
  VEProxyGenerator *generator = [[[VEProxyGenerator alloc]
    initWithFile: asset.fileURL.path
    durationSeconds: asset.durationSeconds
    framesPerSecond: asset.framesPerSecond
    proxyPath: [[VEProxyManager sharedManager] placeOfProxyForAsset: asset]]
    autorelease];
  NSError *error = nil;
  if (![generator make: &error])
    {
      NSLog(@"%@", error);
      return NO;
    }
  return YES;
}

/* The film as the viewer shows it, from the files or from the proxies. */
static VEMLTEngine *engineOf(VEProject *project, BOOL proxies)
{
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  engine.useProxies = proxies;
  if (![engine synchronizeWithProject: project error: NULL])
    return nil;
  return engine;
}

static BOOL showsProxy(VEMLTEngine *engine)
{
  return [[engine mltXMLString] rangeOfString: @"/Proxies/"].location
         != NSNotFound;
}

/* Where the brightness of a picture lies, in pixels from the left and
 * from the top. */
static NSPoint centre(NSData *picture, int width, int height)
{
  const unsigned char *bytes = [picture bytes];
  double sum = 0.0, sumX = 0.0, sumY = 0.0;
  for (int y = 0; y < height; y++)
    for (int x = 0; x < width; x++)
      {
        double light = bytes[(y * width + x) * 3 + 1];
        sum += light;
        sumX += light * x;
        sumY += light * y;
      }
  if (sum <= 0.0)
    return NSMakePoint(-1.0, -1.0);
  return NSMakePoint(sumX / sum, sumY / sum);
}

/* The picture in squares of 32 pixels, each the mean of its pixels: a
 * proxy has fewer lines than its film and is not as sharp, but colours
 * and places are the same. */
static NSData *coarse(NSData *picture, int width, int height)
{
  const unsigned char *bytes = [picture bytes];
  int across = width / 32, down = height / 32;
  NSMutableData *means = [NSMutableData dataWithLength: across * down * 3];
  unsigned char *out = [means mutableBytes];
  for (int j = 0; j < down; j++)
    for (int i = 0; i < across; i++)
      for (int c = 0; c < 3; c++)
        {
          long sum = 0;
          for (int y = 0; y < 32; y++)
            for (int x = 0; x < 32; x++)
              sum += bytes[((j * 32 + y) * width + i * 32 + x) * 3 + c];
          out[(j * across + i) * 3 + c] = (unsigned char) (sum / 1024);
        }
  return means;
}

/* The largest distance of the bar between the two, in pixels of a
 * picture 640 wide, at many moments; and the largest difference of the
 * pictures. */
static void compare(VEProject *project, double from, double to,
                    double *distance, double *difference, double *moved)
{
  VEMLTEngine *original = engineOf(project, NO);
  VEMLTEngine *proxy = engineOf(project, YES);
  *distance = showsProxy(proxy) && !showsProxy(original) ? 0.0 : 1e9;
  *difference = 0.0;
  NSPoint first = NSZeroPoint, last = NSZeroPoint;
  int steps = 14;
  for (int i = 0; i <= steps; i++)
    {
      /* Moments that are on no picture of either rate. */
      double time = from + (to - from) * i / steps + 0.013;
      NSData *a = VETestEnginePicture(original, time, 640, 360);
      NSData *b = VETestEnginePicture(proxy, time, 640, 360);
      NSPoint p = centre(a, 640, 360), q = centre(b, 640, 360);
      *distance = MAX(*distance, hypot(p.x - q.x, p.y - q.y));
      *difference = MAX(*difference,
        VETestPictureDifference(coarse(a, 640, 360), coarse(b, 640, 360)));
      if (i == 0)
        first = p;
      last = p;
    }
  if (moved)
    *moved = hypot(last.x - first.x, last.y - first.y);
}

static double processorSeconds(void)
{
  struct rusage usage;
  getrusage(RUSAGE_SELF, &usage);
  return usage.ru_utime.tv_sec + usage.ru_stime.tv_sec
         + (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6;
}

/* VE_PROXY_MEASURE="<file> <width> <height> <seconds> <rate>": what
 * scrubbing and playing that film cost in the viewer, from the file and
 * from its proxy. Prints; tests nothing. */
static void measure(NSString *given)
{
  setvbuf(stdout, NULL, _IONBF, 0);
  NSArray *parts = [given componentsSeparatedByString: @" "];
  VEProject *project = filmOf(parts[0], [parts[1] intValue],
    [parts[2] intValue], [parts[3] doubleValue], [parts[4] doubleValue],
    nil, NULL);
  project.settings.fps = [parts[4] doubleValue];
  project.settings.width = 1920;
  project.settings.height = 1080;
  double length = [parts[3] doubleValue];
  double start = processorSeconds();
  NSDate *began = [NSDate date];
  if (!makeProxy(project))
    return;
  printf("%s: proxy made in %.1f s (%.1f s of this program's own time), "
         "%lld bytes\n", [[parts[0] lastPathComponent] UTF8String],
         -[began timeIntervalSinceNow], processorSeconds() - start,
         [[[NSFileManager defaultManager] attributesOfItemAtPath:
           [[VEProxyManager sharedManager] proxyPathForAsset:
             [project.assets firstObject]] error: NULL] fileSize]);
  for (int proxies = 0; proxies < 2; proxies++)
    {
      VEMLTEngine *engine = engineOf(project, proxies);
      [engine setPreviewSize: NSMakeSize(960.0, 540.0)];
      [engine renderFrameAtTime: 0.0];
      /* Scrubbing: 24 places all over the film, forwards and back. */
      start = processorSeconds();
      began = [NSDate date];
      for (int i = 0; i < 24; i++)
        [engine renderFrameAtTime:
          fmod(0.37 + i * 0.6180339 * length, length - 0.5)];
      double scrubbed = (processorSeconds() - start) / 24.0;
      double scrubbedClock = -[began timeIntervalSinceNow] / 24.0;
      /* Playing: two seconds, picture after picture. */
      int frames = (int) (2.0 * project.settings.fps);
      [engine renderFrameAtTime: 1.0];
      start = processorSeconds();
      began = [NSDate date];
      for (int i = 1; i <= frames; i++)
        [engine renderFrameAtTime: 1.0 + i / project.settings.fps];
      double played = (processorSeconds() - start) / frames;
      double playedClock = -[began timeIntervalSinceNow] / frames;
      printf("  %s: scrub step %.0f ms processor (%.0f ms clock), "
             "played picture %.1f ms processor (%.1f ms clock; one has "
             "%.1f ms)\n", proxies ? "proxy   " : "original",
             scrubbed * 1000.0, scrubbedClock * 1000.0, played * 1000.0,
             playedClock * 1000.0, 1000.0 / project.settings.fps);
    }
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  [VEWaveformStore setCacheBaseDirectory:
    [VETestFixtureDir() stringByAppendingPathComponent: @"Cache"]];
  const char *given = getenv("VE_PROXY_MEASURE");
  if (given != NULL)
    {
      measure([NSString stringWithUTF8String: given]);
      VETestCleanupFixtures();
      _exit(0);
    }
  double distance, difference, moved;
  VEClip *clip = nil;

  /* A film as it comes from a camera. */
  NSString *bar = made(@"bar.mp4", [NSString stringWithFormat:
    @"-f lavfi -i \"%@\" %@ -c:v libx264 -preset veryfast -g 90 "
    @"-pix_fmt yuv420p -c:a aac -b:a 128k", kBar, kSweep]);
  VEProject *project = filmOf(bar, 1280, 720, 6.0, 30.0, @"aac", &clip);
  VEMLTEngine *before = engineOf(project, YES);
  PASS(before != nil && !showsProxy(before),
       "a film without a proxy is shown from its own file");
  PASS(makeProxy(project), "its proxy is made");
  compare(project, 0.2, 5.6, &distance, &difference, &moved);
  PASS(moved > 200.0, "the bar of the film moves (%.0f pixels)", moved);
  PASS(distance < 1.0 && difference < 2.0,
       "the proxy shows the same picture at every moment "
       "(bar %.2f pixels apart, pictures %.1f)", distance, difference);

  VETestSound a = VETestEngineSound(engineOf(project, NO), 1.0, 2.0, 0);
  VETestSound b = VETestEngineSound(engineOf(project, YES), 1.0, 2.0, 0);
  double worst = 0.0;
  for (NSInteger i = 0; i < a.count && i < b.count; i++)
    worst = MAX(worst, fabs(a.samples[i] - b.samples[i]));
  PASS(a.count > 90000 && a.count == b.count && VETestLevel(a) > 0.1
       && worst < 0.0001,
       "and plays the same sound, sample for sample (%.6f apart)", worst);
  VETestFreeSound(a);
  VETestFreeSound(b);

  /* The clip is cut, twice as fast, backwards, held, small in a corner. */
  clip.sourceIn = 1.0;
  clip.sourceOut = 5.0;
  compare(project, 0.2, 3.6, &distance, &difference, &moved);
  PASS(distance < 1.0 && difference < 2.0 && moved > 150.0,
       "the same for a clip that starts inside the film (%.2f, %.1f)",
       distance, difference);
  clip.speed = 2.0;
  compare(project, 0.1, 1.8, &distance, &difference, &moved);
  PASS(distance < 1.0 && difference < 2.0 && moved > 150.0,
       "at double speed (%.2f, %.1f)", distance, difference);
  clip.reversed = YES;
  compare(project, 0.1, 1.8, &distance, &difference, &moved);
  PASS(distance < 1.0 && difference < 2.0 && moved > 150.0,
       "backwards (%.2f, %.1f)", distance, difference);
  clip.reversed = NO;
  clip.speed = 1.0;
  [clip.scaleKeyframes setValue: 0.4 atTime: 0.0];
  [clip.positionXKeyframes setValue: 0.25 atTime: 0.0];
  [clip.positionYKeyframes setValue: -0.2 atTime: 0.0];
  compare(project, 0.2, 3.6, &distance, &difference, &moved);
  PASS(distance < 1.0 && difference < 2.0 && moved > 50.0,
       "and small in a corner of the frame (%.2f, %.1f)", distance,
       difference);

  /* A frame rate that changes: 30 pictures in the first second, then 10
   * a second. */
  NSString *uneven = made(@"uneven.mp4", [NSString stringWithFormat:
    @"-f lavfi -i \"%@,select='lt(n,30)+not(mod(n,3))'\" %@ -fps_mode vfr "
    @"-c:v libx264 -preset veryfast -g 90 -pix_fmt yuv420p -c:a aac",
    kBar, kSweep]);
  project = filmOf(uneven, 1280, 720, 6.0, 30.0, @"aac", NULL);
  PASS(makeProxy(project), "a film with a changing frame rate has a proxy");
  compare(project, 0.2, 5.6, &distance, &difference, &moved);
  PASS(distance < 1.0 && difference < 2.0 && moved > 200.0,
       "which shows the same picture at every moment (%.2f, %.1f)",
       distance, difference);

  /* Turned by a note in its file. */
  NSString *upright = [VETestFixtureDir()
    stringByAppendingPathComponent: @"upright.mp4"];
  VETestRunShell([NSString stringWithFormat:
    @"ffmpeg -nostdin -v error -y -display_rotation 90 -i '%@' -c copy '%@'",
    bar, upright]);
  project = filmOf(upright, 720, 1280, 6.0, 30.0, @"aac", NULL);
  PASS(makeProxy(project), "a film that is turned has a proxy");
  compare(project, 0.2, 5.6, &distance, &difference, &moved);
  PASS(distance < 1.0 && difference < 2.0 && moved > 60.0,
       "which is turned the same way (%.2f, %.1f; the bar moves %.0f)",
       distance, difference, moved);

  /* Pixels that are not square, and a picture that is not 16:9. */
  NSString *wide = made(@"wide.mp4",
    @"-f lavfi -i testsrc2=s=720x576:r=25:d=3,setsar=64/45 "
    @"-c:v libx264 -preset veryfast -pix_fmt yuv420p");
  project = filmOf(wide, 720, 576, 3.0, 25.0, nil, NULL);
  PASS(makeProxy(project), "a film with pixels that are not square has one");
  compare(project, 0.2, 2.6, &distance, &difference, NULL);
  PASS(distance < 1.0 && difference < 2.0,
       "which has the same shape (%.2f, %.1f)", distance, difference);
  NSString *narrow = made(@"narrow.mp4",
    @"-f lavfi -i testsrc2=s=1440x1080:r=25:d=3 "
    @"-c:v libx264 -preset veryfast -pix_fmt yuv420p");
  project = filmOf(narrow, 1440, 1080, 3.0, 25.0, nil, NULL);
  PASS(makeProxy(project), "a film of 4:3 has one");
  compare(project, 0.2, 2.6, &distance, &difference, NULL);
  PASS(distance < 1.0 && difference < 2.0,
       "which stands at the same place in the frame (%.2f, %.1f)",
       distance, difference);

  /* Colours over the full range, as telephones write them. */
  NSString *full = made(@"full.mp4",
    @"-f lavfi -i testsrc2=s=1280x720:r=25:d=3 "
    @"-vf scale=out_range=full -c:v libx264 -preset veryfast "
    @"-pix_fmt yuvj420p -color_range pc");
  project = filmOf(full, 1280, 720, 3.0, 25.0, nil, NULL);
  PASS(makeProxy(project), "a film with full range colours has one");
  compare(project, 0.2, 2.6, &distance, &difference, NULL);
  PASS(distance < 1.0 && difference < 2.0,
       "which has the same colours (%.2f, %.1f)", distance, difference);

  /* A proxy that shows something else than its film: blue for red. */
  project = filmOf(VETestRedMP4(), 320, 240, 2.0, 25.0, nil, NULL);
  project.settings.width = 320;
  project.settings.height = 240;
  VEMediaAsset *red = [project.assets firstObject];
  NSString *place = [[VEProxyManager sharedManager]
    placeOfProxyForAsset: red];
  VETestRunShell([NSString stringWithFormat:
    @"ffmpeg -nostdin -v error -y -i '%@' -c copy -f mov '%@'",
    VETestBlueMP4(), place]);
  NSData *shown = VETestEnginePicture(engineOf(project, YES), 0.5, 320, 240);
  const unsigned char *pixel = (const unsigned char *) [shown bytes]
                               + (120 * 320 + 160) * 3;
  PASS(pixel[2] > 150 && pixel[0] < 80,
       "the viewer shows the proxy (%d %d %d)", pixel[0], pixel[1],
       pixel[2]);
  shown = VETestEnginePicture(engineOf(project, NO), 0.5, 320, 240);
  pixel = (const unsigned char *) [shown bytes] + (120 * 320 + 160) * 3;
  PASS(pixel[0] > 150 && pixel[2] < 80,
       "and the film without proxies (%d %d %d)", pixel[0], pixel[1],
       pixel[2]);
  NSError *error = nil;
  NSString *exported = VETestExport(project, @"exported.mp4", nil, &error);
  shown = VETestFilePicture(exported, 0.5, 320, 240);
  pixel = (const unsigned char *) [shown bytes] + (120 * 320 + 160) * 3;
  PASS(shown != nil && pixel[0] > 150 && pixel[2] < 80,
       "the export is made from the film itself (%d %d %d)", pixel[0],
       pixel[1], pixel[2]);
  NSString *xml = [VEMLTEngine exportXMLStringForProject: project
    width: 320 height: 240 fps: 25.0 error: NULL];
  PASS(xml != nil && [xml rangeOfString: @"/Proxies/"].location == NSNotFound
       && [xml rangeOfString: [red.fileURL.path lastPathComponent]].location
          != NSNotFound,
       "no proxy is named in what is exported");

  /* The file changes: the proxy is not its picture any more. */
  NSString *copy = [VETestFixtureDir()
    stringByAppendingPathComponent: @"changing.mp4"];
  [[NSFileManager defaultManager] copyItemAtPath: VETestRedMP4() toPath: copy
                                           error: NULL];
  project = filmOf(copy, 320, 240, 2.0, 25.0, nil, NULL);
  VETestRunShell([NSString stringWithFormat:
    @"ffmpeg -nostdin -v error -y -i '%@' -c copy -f mov '%@'",
    VETestBlueMP4(), [[VEProxyManager sharedManager]
      placeOfProxyForAsset: [project.assets firstObject]]]);
  PASS(showsProxy(engineOf(project, YES)), "a copy of the film has a proxy");
  NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath: copy];
  [handle seekToEndOfFile];
  [handle writeData: [NSData dataWithBytes: "free" length: 4]];
  [handle closeFile];
  PASS(!showsProxy(engineOf(project, YES)),
       "which is not shown any more when the file has changed");

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
