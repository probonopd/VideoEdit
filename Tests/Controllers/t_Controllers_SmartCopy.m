/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* An export copies the pictures that the film does not change and encodes
 * only what touches a cut or an edit. Every film here is exported twice, the
 * fast and the slow way, and both files are decoded frame by frame: what was
 * copied must be the source's own pictures to the bit, what was encoded
 * must look like the slow export, the sound must be the same and in step.
 * The fast file is also decoded from places around every seam, by FFmpeg
 * with errors fatal and by MLT. How much was encoded is counted, not timed.
 *
 * With VE_COPY_MEASURE set it measures instead: processor time and clock of
 * the five films of the brief, "fast" or "slow" as the variable says. The
 * fixtures are kept in VE_COPY_FIXTURES between runs. Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import <sys/resource.h>
#import <sys/time.h>
#import "Testing.h"
#import "VECaptureSession.h"
#import "VEClip.h"
#import "VEClip+Zoom.h"
#import "VECopyPlan.h"
#import "VECopyProbe.h"
#import "VECopySource.h"
#import "VEExportSettings.h"
#import "VEFilmExport.h"
#import "VEMediaAsset.h"
#import "VEMediaEngine.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VESmartCopy.h"
#import "VESubtitle.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VETrack.h"
#include <unistd.h>

static NSString *dir = nil;
static NSString *fixtures = nil;
/* Of the films and their files: small for the tests, Full HD to measure. */
static int W = 640, H = 360;

static NSString *Shell(NSString *format, ...)
{
  va_list arguments;
  va_start(arguments, format);
  NSString *command = [[[NSString alloc] initWithFormat: format
                                              arguments: arguments] autorelease];
  va_end(arguments);
  FILE *pipe = popen([command UTF8String], "r");
  NSMutableData *data = [NSMutableData data];
  char buffer[65536];
  size_t got;
  while ((got = fread(buffer, 1, sizeof(buffer), pipe)) > 0)
    [data appendBytes: buffer length: got];
  pclose(pipe);
  return [[[[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding]
            autorelease]
    stringByTrimmingCharactersInSet: [NSCharacterSet newlineCharacterSet]];
}

static void RunLoop(double seconds)
{
  [[NSRunLoop currentRunLoop]
    runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static double ProcessorSeconds(void)
{
  double seconds = 0.0;
  int who[] = { RUSAGE_SELF, RUSAGE_CHILDREN };
  for (int i = 0; i < 2; i++)
    {
      struct rusage usage;
      getrusage(who[i], &usage);
      seconds += usage.ru_utime.tv_sec + usage.ru_utime.tv_usec / 1e6
        + usage.ru_stime.tv_sec + usage.ru_stime.tv_usec / 1e6;
    }
  return seconds;
}

#pragma mark - Films

/* 1920x1080 at 30 pictures a second, noisy, with a tone; a picture every
 * two seconds stands alone unless told otherwise. */
static NSString *Fixture(NSString *name, NSString *encoder)
{
  NSString *path = [fixtures stringByAppendingPathComponent: name];
  if (![[NSFileManager defaultManager] fileExistsAtPath: path])
    Shell(@"ffmpeg -nostdin -v error -y -f lavfi -i "
          @"testsrc2=s=1920x1080:r=30,noise=alls=12:allf=t -f lavfi -i "
          @"sine=f=440 -af volume=8 -t 60 %@ -pix_fmt yuv420p "
          @"-c:a aac -b:a 192k '%@'", encoder, path);
  return path;
}

static NSString *H264(void)
{
  return Fixture(@"h264.mp4", @"-c:v libx264 -preset veryfast -b:v 8M -g 60");
}

static NSString *HEVC(void)
{
  return Fixture(@"hevc.mp4", @"-c:v libx265 -preset ultrafast -x265-params "
                 @"log-level=error:open-gop=0 -b:v 6M -g 60 -tag:v hvc1");
}

/* A minute of the test display, recorded as the application records. */
static NSString *Screen(void)
{
  NSString *path = [fixtures stringByAppendingPathComponent: @"Screen.mkv"];
  if ([[NSFileManager defaultManager] fileExistsAtPath: path])
    return path;
  double seconds = [[[NSProcessInfo processInfo] environment][@"VE_COPY_SCREEN_SECONDS"]
                     doubleValue] ?: 60.0;
  VECaptureSetup *setup = [[VECaptureSetup new] autorelease];
  setup.source = [VECaptureSource sourceWithKind: VECaptureKindArea
    frame: NSMakeRect(0, 0, W, H) name: @"Area"];
  VECaptureSession *session = [[[VECaptureSession alloc]
    initWithSetup: setup
             path: [fixtures stringByAppendingPathComponent: @"Screen"]]
    autorelease];
  NSError *error = nil;
  if (![session start: &error])
    [NSException raise: NSGenericException format: @"No recording: %@", error];
  while ([session elapsed] < seconds)
    [NSThread sleepForTimeInterval: 0.02];
  VERecording *recording = [session finish: &error];
  if (recording == nil)
    [NSException raise: NSGenericException format: @"No recording: %@", error];
  [[NSFileManager defaultManager] moveItemAtPath: recording.picturePath
                                          toPath: path error: NULL];
  return path;
}

static VEProject *Film(void)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 30.0;
  project.settings.width = W;
  project.settings.height = H;
  return project;
}

static VEClip *Add(VEProject *project, NSString *path, double from, double to)
{
  VEMediaAsset *asset = nil;
  for (VEMediaAsset *known in project.assets)
    if ([[known.fileURL path] isEqualToString: path])
      asset = known;
  if (asset == nil)
    {
      asset = [[VEMediaAsset new] autorelease];
      asset.fileURL = [NSURL fileURLWithPath: path];
      asset.mediaType = VEMediaTypeVideo;
      asset.durationSeconds = [Shell(@"ffprobe -v error -show_entries "
        @"format=duration -of csv=p=0 '%@'", path) doubleValue];
      asset.width = W;
      asset.height = H;
      asset.framesPerSecond = 30.0;
      asset.hasAudio = [Shell(@"ffprobe -v error -select_streams a "
        @"-show_entries stream=index -of csv=p=0 '%@'", path) length] > 0;
      [project addAsset: asset];
    }
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = from;
  clip.sourceOut = to;
  [project.timeline appendClipsToMain: @[ clip ]];
  return clip;
}

static VEProject *Whole(NSString *path)
{
  VEProject *project = Film();
  Add(project, path, 0.0, 60.0);
  return project;
}

/* Both ends lie in the middle of a group of pictures. */
static VEProject *Trimmed(NSString *path)
{
  VEProject *project = Film();
  Add(project, path, 10.5, 50.5);
  return project;
}

/* Eleven pieces of four seconds, none beginning where a group does. */
static VEProject *TenCuts(NSString *path)
{
  VEProject *project = Film();
  for (int i = 0; i < 11; i++)
    {
      double from = 0.7 + ((i * 7) % 11) * 5.0;
      Add(project, path, from, from + 4.0);
    }
  return project;
}

static VEClip *Caption(VEProject *project, NSString *text, double at)
{
  VEClip *title = [[VEClip titleClipWithText: text durationSeconds: 2.0]
                    autorelease];
  title.timelineStart = at;
  [[project.timeline trackForKind: VETrackKindTitles] addClip: title];
  return title;
}

/* A recording with a few cuts, two captions and one zoom. */
static VEProject *Demo(NSString *path)
{
  VEProject *project = Film();
  Add(project, path, 1.3, 14.1);
  VEClip *zoomed = Add(project, path, 16.4, 33.0);
  Add(project, path, 35.2, 47.9);
  Add(project, path, 49.0, 59.0);
  [zoomed zoomToArea: NSMakeRect(W / 8, H / 8, W / 2, H / 2) atTime: 5.0
          forSeconds: 3.0 frameSize: NSMakeSize(W, H)];
  Caption(project, @"Ctrl+S", 4.0);
  Caption(project, @"Ctrl+Z", 40.0);
  return project;
}

#pragma mark - Exporting

typedef struct
{
  NSString *path;
  NSString *error;
  double clock;
  double processor;
  long frames;
  long encoded;
  /* How often the progress went back, and where it ended. */
  long steps, regressions;
  double lastProgress;
} Run;

static VEExportCodec codec = VEExportCodecH264;
/* Seconds after which the next export is cancelled; 0 for never. */
static double cancelAfter = 0.0;

/* Exports and waits. Fast is the application's way, slow the way it was
 * before pictures were copied. */
static Run Export(VEProject *project, VEExportPurpose purpose, BOOL fast,
                  NSString *name)
{
  Run run = { nil, nil, 0, 0, 0, -1, 0, 0, 0 };
  VEExportSettings *settings =
    [VEExportSettings settingsForPurpose: purpose project: project];
  settings.gpuType = VEExportGpuTypeNone;
  settings.codec = codec;
  settings.includesChapters = [VEExportSettings hasNamedMarkers: project];
  NSString *path = [dir stringByAppendingPathComponent: name];
  [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  VEFilmExport *export = [[[VEFilmExport alloc]
    initWithProject: project settings: settings path: path] autorelease];
  export.copiesPictures = fast;
  __block BOOL over = NO;
  __block NSString *failure = nil;
  export.completionHandler = ^(NSError *warning, NSError *error) {
    (void)warning;
    failure = [[error localizedDescription] copy];
    over = YES;
  };
  __block long steps = 0, regressions = 0;
  __block double last = 0.0;
  __block VEFilmExport *watched = export;
  export.changeHandler = ^{
    if (watched.phase != VEFilmExportPhaseRendering)
      return;
    steps++;
    /* Back to nothing once is the slow way after a copy that failed. */
    if (watched.progress < last - 1e-9 && watched.progress > 0.0)
      regressions++;
    last = watched.progress;
  };
  NSDate *begin = [NSDate date];
  double before = ProcessorSeconds();
  [export start];
  BOOL cancelled = NO;
  while (!over && -[begin timeIntervalSinceNow] < 900.0)
    {
      RunLoop(0.02);
      if (cancelAfter > 0.0 && !cancelled
          && -[begin timeIntervalSinceNow] > cancelAfter)
        {
          cancelled = YES;
          [export cancel];
        }
    }
  run.steps = steps;
  run.regressions = regressions;
  run.lastProgress = last;
  run.clock = -[begin timeIntervalSinceNow];
  run.processor = ProcessorSeconds() - before;
  run.error = [failure autorelease];
  run.encoded = export.encodedFrames;
  run.frames = lround([project.timeline totalDuration] * project.settings.fps);
  if (over && failure == nil)
    run.path = path;
  return run;
}

#pragma mark - Measuring

static void Measure(NSString *way)
{
  W = 1920;
  H = 1080;
  if ([[[NSProcessInfo processInfo] environment][@"VE_COPY_CODEC"]
        isEqualToString: @"hevc"])
    codec = VEExportCodecH265;
  BOOL fast = [way isEqualToString: @"fast"];
  NSString *only = [[NSProcessInfo processInfo] environment][@"VE_COPY_CASE"];
  struct { NSString *name; VEProject *(*film)(NSString *);
           NSString *(*source)(void); VEExportPurpose purpose; } cases[] = {
    { @"whole", Whole, H264, VEExportPurposeBest },
    { @"trim", Trimmed, H264, VEExportPurposeBest },
    { @"cuts", TenCuts, H264, VEExportPurposeBest },
    { @"hevc", Whole, HEVC, VEExportPurposeBest },
    { @"screen", Demo, Screen, VEExportPurposeScreen },
  };
  for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++)
    {
      if (only != nil && ![only isEqualToString: cases[i].name])
        continue;
      VEProject *project = cases[i].film(cases[i].source());
      if (cases[i].source == HEVC)
        project.settings.codec = VEExportCodecH265;
      Run run = Export(project, cases[i].purpose, fast, @"measured.mp4");
      double load[1] = { 0 };
      getloadavg(load, 1);
      printf("MEASURED %s %s frames %ld encoded %ld clock %.1f s "
             "processor %.1f s fps %.1f load %.1f bytes %llu %s\n",
             [cases[i].name UTF8String], [way UTF8String], run.frames,
             run.encoded, run.clock, run.processor, run.frames / run.clock,
             load[0],
             [[[NSFileManager defaultManager] attributesOfItemAtPath:
               run.path ?: @"" error: NULL] fileSize],
             run.error ? [run.error UTF8String] : "");
      fflush(stdout);
    }
}

#pragma mark - Looking at files

/* Twelve seconds, 640x360, that are different in every frame and tell a
 * neighbour from the right one by far; the sound rises, so that a second
 * of it is like no other. The colours are named, as a recording names
 * them. */
static NSString *Small(NSString *name, NSString *encoder)
{
  NSString *path = [dir stringByAppendingPathComponent: name];
  if (![[NSFileManager defaultManager] fileExistsAtPath: path])
    Shell(@"ffmpeg -nostdin -v error -y -f lavfi -i "
          @"testsrc2=s=640x360:r=30,scroll=h=0.013:v=0.021 -f lavfi -i "
          @"\"aevalsrc=0.5*sin(2*PI*(200+60*t)*t):s=48000\" -t 12 %@ "
          @"-pix_fmt yuv420p -colorspace bt709 -color_primaries bt709 "
          @"-color_trc bt709 -color_range tv -c:a aac -b:a 128k '%@'",
          encoder, path);
  return path;
}

/* x264 as most files are made: pictures out of order, a bitrate. */
static NSString *Reordered(void)
{
  return Small(@"reordered.mp4",
               @"-c:v libx264 -preset veryfast -b:v 1500k -g 30");
}

/* As the application records. */
static NSString *Recorded(void)
{
  return Small(@"recorded.mkv", @"-c:v libx264 -preset ultrafast -crf 16 "
               @"-g 60 -output_ts_offset 0.4");
}

static NSArray<NSString *> *Lines(NSString *text)
{
  NSMutableArray *lines = [NSMutableArray array];
  for (NSString *line in [text componentsSeparatedByString: @"\n"])
    if ([line length] > 0)
      [lines addObject: line];
  return lines;
}

/* The mean squared error of every frame of a stretch of one file against
 * a stretch of another, paired in their order; nil when one has fewer. */
static NSArray<NSNumber *> *Errors(NSString *a, long firstA, NSString *b,
                                   long firstB, long count)
{
  NSString *stats = [dir stringByAppendingPathComponent: @"psnr.log"];
  Shell(@"ffmpeg -nostdin -v error -i '%@' -i '%@' -lavfi \""
        @"[0:v]trim=start_frame=%ld:end_frame=%ld,settb=1/30,setpts=N,"
        @"setparams=colorspace=bt709:range=tv[a];"
        @"[1:v]trim=start_frame=%ld:end_frame=%ld,settb=1/30,setpts=N,"
        @"setparams=colorspace=bt709:range=tv[b];"
        @"[a][b]psnr=stats_file=%@\" -f null - 2>&1", a, b, firstA,
        firstA + count, firstB, firstB + count, stats);
  NSMutableArray *errors = [NSMutableArray array];
  for (NSString *line in Lines([NSString stringWithContentsOfFile: stats
                                 encoding: NSUTF8StringEncoding error: NULL]))
    {
      NSRange mse = [line rangeOfString: @"mse_avg:"];
      if (mse.location != NSNotFound)
        [errors addObject: @([[line substringFromIndex: NSMaxRange(mse)]
                               doubleValue])];
    }
  return (long)[errors count] == count ? errors : nil;
}

static double PSNR(double mse)
{
  return mse <= 0.0 ? 100.0 : 10.0 * log10(255.0 * 255.0 / mse);
}

static double Worst(NSArray<NSNumber *> *errors)
{
  double worst = errors == nil ? 0.0 : 100.0;
  for (NSNumber *error in errors)
    worst = MIN(worst, PSNR([error doubleValue]));
  return worst;
}

/* The checksum of every decoded frame, in order; any error ends it. */
static NSArray<NSString *> *Pictures(NSString *path)
{
  return Lines(Shell(@"ffmpeg -nostdin -v error -xerror -err_detect explode "
    @"-i '%@' -an -f framemd5 - 2>&1 | grep -v '^#' | awk '{print $NF}'",
    path));
}

/* The same of one frame that a player jumped to. */
static NSString *PictureAfterSeek(NSString *path, long frame)
{
  return Shell(@"ffmpeg -nostdin -v error -xerror -err_detect explode "
    @"-ss %.6f -i '%@' -an -frames:v 1 -f framemd5 - 2>&1 | grep -v '^#' "
    @"| awk '{print $NF}'", MAX(0.0, (frame - 0.25) / 30.0), path);
}

/* When each frame is shown, sorted, in milliseconds. */
static NSArray<NSNumber *> *Times(NSString *path)
{
  NSMutableArray *times = [NSMutableArray array];
  for (NSString *line in Lines(Shell(@"ffprobe -v error -select_streams v "
         @"-show_entries packet=pts_time -of csv=p=0 '%@'", path)))
    [times addObject: @(lround([line doubleValue] * 1000.0))];
  return [times sortedArrayUsingSelector: @selector(compare:)];
}

static double Start(NSString *path, NSString *stream)
{
  return [Shell(@"ffprobe -v error -select_streams %@ -show_entries "
    @"stream=start_time -of csv=p=0 '%@'", stream, path) doubleValue];
}

static NSData *Sound(NSString *path)
{
  NSString *raw = [dir stringByAppendingPathComponent: @"sound.raw"];
  Shell(@"ffmpeg -nostdin -v error -y -i '%@' -vn -ac 1 -ar 48000 -f s16le "
        @"'%@' 2>&1", path, raw);
  return [NSData dataWithContentsOfFile: raw];
}

/* How much two sounds differ, as a part of how loud they are. */
static double SoundDifference(NSData *a, NSData *b)
{
  const int16_t *x = [a bytes], *y = [b bytes];
  NSUInteger count = MIN([a length], [b length]) / 2;
  double difference = 0.0, level = 0.0;
  for (NSUInteger i = 0; i < count; i++)
    {
      difference += ((double)x[i] - y[i]) * ((double)x[i] - y[i]);
      level += (double)x[i] * x[i];
    }
  if (count > 0 && level == 0.0)
    return difference == 0.0 ? 0.0 : 1.0;
  return count == 0 ? 1.0 : sqrt(difference / level);
}

static BOOL StartsAtOnce(NSString *path)
{
  return [Shell(@"ffprobe -v trace '%@' 2>&1 | grep -oE "
    @"\"type:'(moov|mdat)' parent:'root'\" | head -1", path)
    hasPrefix: @"type:'moov'"];
}

static NSString *Tag(NSString *path)
{
  return Shell(@"ffprobe -v error -select_streams v -show_entries "
               @"stream=codec_tag_string -of csv=p=0 '%@'", path);
}

/* What MLT makes of a file, every frame without loss. */
static NSString *SeenByMLT(NSString *path)
{
  NSString *profile = [dir stringByAppendingPathComponent: @"profile"];
  [[NSString stringWithFormat:
    @"description=t\nframe_rate_num=30\nframe_rate_den=1\nwidth=%d\n"
    @"height=%d\nprogressive=1\nsample_aspect_num=1\nsample_aspect_den=1\n"
    @"display_aspect_num=16\ndisplay_aspect_den=9\ncolorspace=709\n", W, H]
    writeToFile: profile atomically: YES encoding: NSUTF8StringEncoding
          error: NULL];
  NSString *seen = [dir stringByAppendingPathComponent: @"mlt.mkv"];
  Shell(@"melt -profile '%@' '%@' -consumer avformat:'%@' vcodec=ffv1 "
        @"pix_fmt=yuv420p an=1 >/dev/null 2>&1", profile, path, seen);
  return seen;
}

static VECopyPlan *PlanOf(VEProject *project, VEExportSettings *settings)
{
  NSMutableDictionary *sources = [NSMutableDictionary dictionary];
  VECopyRequest *request = [settings copyRequest];
  for (NSString *path in [VECopyPlan pathsOfSourcesForProject: project
                                                      request: request])
    sources[path] = [VECopyProbe sourceForPath: path tool: nil];
  return [VECopyPlan planForProject: project request: request
                            sources: sources
                      mixesEncoders: [VESmartCopy mixesEncoders]];
}

#pragma mark - Tests

/* A film both ways, and everything that must be the same. plain: the film
 * shows nothing but its files' pictures, so that every copied frame can be
 * held against the file. Returns the fast film. */
static NSString *CheckFilm(const char *name, VEProject *project,
                           VEExportPurpose purpose, long encoded,
                           NSString *tag, BOOL plain)
{
  VEExportSettings *settings =
    [VEExportSettings settingsForPurpose: purpose project: project];
  settings.codec = codec;
  VECopyPlan *plan = PlanOf(project, settings);
  Run slow = Export(project, purpose, NO,
                    [NSString stringWithFormat: @"%s-slow.mp4", name]);
  Run fast = Export(project, purpose, YES,
                    [NSString stringWithFormat: @"%s-fast.mp4", name]);
  PASS(slow.path != nil && fast.path != nil, "%s: both exports end well (%s)",
       name, [fast.error ?: slow.error ?: @"-" UTF8String]);
  if (slow.path == nil || fast.path == nil)
    return nil;
  PASS(fast.encoded == encoded && plan.encodedFrames == encoded
       && slow.encoded == fast.frames,
       "%s: %ld of %ld frames are encoded, the others copied (%ld, planned "
       "%ld; the slow way %ld)", name, encoded, fast.frames, fast.encoded,
       (long)plan.encodedFrames, slow.encoded);

  PASS(fast.regressions == 0 && fast.steps > 2 && fast.lastProgress > 0.8,
       "%s: the progress only goes forward, to the end (%ld steps, %ld "
       "back, %.2f at last)", name, fast.steps, fast.regressions,
       fast.lastProgress);

  NSArray<NSString *> *pictures = Pictures(fast.path);
  PASS((long)[pictures count] == fast.frames
       && [[pictures lastObject] length] == 32,
       "%s: every frame is decoded without an error (%lu, %s)", name,
       (unsigned long)[pictures count], [[pictures lastObject] UTF8String]);
  PASS_EQUAL(Times(fast.path), Times(slow.path),
             "%s: every frame is shown when the slow export shows it", name);
  PASS(fabs(Start(fast.path, @"v") - Start(slow.path, @"v")) < 0.002
       && fabs(Start(fast.path, @"a") - Start(slow.path, @"a")) < 0.002,
       "%s: pictures and sound begin when they do there (%.3f %.3f, %.3f "
       "%.3f)", name, Start(fast.path, @"v"), Start(fast.path, @"a"),
       Start(slow.path, @"v"), Start(slow.path, @"a"));

  NSArray<NSNumber *> *errors =
    Errors(fast.path, 0, slow.path, 0, fast.frames);
  PASS(Worst(errors) > 30.0,
       "%s: every frame looks like the slow export's (%.1f dB at worst)",
       name, Worst(errors));

  /* Held against the files: what was copied is the file's own picture. */
  long same = 0, compared = 0;
  double worst = 100.0;
  for (VEClip *clip in plain ? project.timeline.mainTrack.clips : @[])
    {
      long first = lround(clip.timelineStart * 30.0);
      long count = lround([clip timelineEnd] * 30.0) - first;
      NSString *file =
        [[project assetWithID: clip.assetID].fileURL path];
      NSArray<NSNumber *> *against =
        Errors(fast.path, first, file, lround(clip.sourceIn * 30.0), count);
      for (NSNumber *error in against)
        same += [error doubleValue] == 0.0;
      compared += [against count];
      worst = MIN(worst, Worst(against));
    }
  if (plain)
    PASS(compared == fast.frames && same >= fast.frames - encoded
         && worst > 30.0,
         "%s: the %ld copied frames are the files' pictures to the bit, the "
         "others look like them (%ld of %ld the same, %.1f dB at worst)",
         name, fast.frames - encoded, same, compared, worst);

  /* Around every seam, and where nothing is. */
  NSMutableArray<NSNumber *> *places = [NSMutableArray array];
  for (VECopyStretch *stretch in plan.stretches)
    for (long frame = stretch.firstFrame - 2; frame <= stretch.firstFrame + 2;
         frame++)
      if (frame >= 0 && frame < fast.frames)
        [places addObject: @(frame)];
  [places addObject: @(fast.frames / 3)];
  [places addObject: @(fast.frames - 1)];
  long wrong = 0;
  for (NSNumber *place in places)
    wrong += ![PictureAfterSeek(fast.path, [place longValue])
                isEqualToString: pictures[[place longValue]]];
  NSMutableString *missed = [NSMutableString string];
  for (NSNumber *place in places)
    if (![PictureAfterSeek(fast.path, [place longValue])
           isEqualToString: pictures[[place longValue]]])
      [missed appendFormat: @" %@", place];
  PASS(wrong == 0, "%s: a jump to any of %lu frames around the seams shows "
       "that frame (%ld do not:%s)", name, (unsigned long)[places count],
       wrong, [missed UTF8String]);

  NSArray<NSNumber *> *mlt =
    Errors(SeenByMLT(fast.path), 0, fast.path, 0, fast.frames);
  PASS(Worst(mlt) > 35.0, "%s: MLT decodes the same pictures (%.1f dB at "
       "worst)", name, Worst(mlt));

  NSData *sound = Sound(fast.path), *slowSound = Sound(slow.path);
  PASS([sound length] > 0
       && labs((long)[sound length] - (long)[slowSound length]) <= 4096
       && SoundDifference(sound, slowSound) < 0.02,
       "%s: the sound is the slow export's, sample by sample (%.4f apart, "
       "%ld and %ld bytes)", name, SoundDifference(sound, slowSound),
       (long)[sound length], (long)[slowSound length]);
  PASS_EQUAL(Tag(fast.path), tag, "%s: the stream is of the usual kind",
             name);
  PASS(StartsAtOnce(fast.path), "%s: the index stands at the beginning",
       name);
  /* The track of the chapters is one that ffmpeg has a remark on in any
   * film of ours; nothing else may be said, and nothing that the slow
   * export's film is not told too. */
  NSString *(^remarks)(NSString *) = ^(NSString *path) {
    return [NSString stringWithFormat: @"%@%@",
      Shell(@"ffprobe -v warning -show_entries format=duration -of csv=p=0 "
            @"'%@' 2>&1 >/dev/null", path),
      Shell(@"ffmpeg -nostdin -v warning -i '%@' -f null - 2>&1", path)];
  };
  NSString *said = remarks(fast.path);
  PASS([said isEqualToString: remarks(slow.path)]
       && ([said length] == 0
           || ([said hasPrefix: @"Unsupported codec with id 98314"]
               && [Lines(said) count] == 1)),
       "%s: the film is read and played without a warning (%s)", name,
       [said UTF8String]);
  return fast.path;
}

static void CheckCopies(void)
{
  VEProject *whole = Film();
  Add(whole, Reordered(), 0.0, 12.0);
  VETimelineMarker *marker = [[VETimelineMarker new] autorelease];
  marker.time = 4.0;
  marker.label = @"Second Part";
  [whole.timeline addMarker: marker];
  NSString *film = CheckFilm("whole", whole, VEExportPurposeBest, 0,
                             @"avc1", YES);
  PASS([Shell(@"ffprobe -v error -show_chapters '%@'", film ?: @"")
         rangeOfString: @"Second Part"].location != NSNotFound,
       "whole: the chapter is in the film");

  /* Cuts inside groups of pictures that are stored out of order. */
  VEProject *cuts = Film();
  Add(cuts, Reordered(), 1.4, 4.7);
  Add(cuts, Reordered(), 7.3, 11.6);
  Add(cuts, Reordered(), 0.2, 3.1);
  VEExportSettings *settings =
    [VEExportSettings settingsForPurpose: VEExportPurposeBest project: cuts];
  VECopyPlan *plan = PlanOf(cuts, settings);
  PASS(plan.copiedFrames > 180 && plan.encodedFrames > 30
       && plan.encodedFrames < 120 && !plan.needsParameterSetsInStream
       && plan.encoderArguments != nil,
       "cuts: our encoder can go on with a file that x264 made (%s)",
       [[plan summary] UTF8String]);
  CheckFilm("cuts", cuts, VEExportPurposeBest, plan.encodedFrames,
            @"avc1", YES);
}

/* What the owner does most: a recording with cuts, two captions and a
 * zoom. */
static void CheckRecording(void)
{
  VEProject *demo = Film();
  Add(demo, Recorded(), 0.3, 3.4);
  VEClip *zoomed = Add(demo, Recorded(), 4.1, 9.0);
  Add(demo, Recorded(), 9.5, 11.8);
  [zoomed zoomToArea: NSMakeRect(80, 45, 320, 180) atTime: 2.0
          forSeconds: 1.0 frameSize: NSMakeSize(W, H)];
  Caption(demo, @"Ctrl+S", 1.0).timelineStart = 1.0;
  [[[demo.timeline trackForKind: VETrackKindTitles].clips firstObject]
    setSourceOut: 0.5];
  VEExportSettings *settings =
    [VEExportSettings settingsForPurpose: VEExportPurposeScreen project: demo];
  VECopyPlan *plan = PlanOf(demo, settings);
  PASS(plan.copiedFrames > plan.frameCount / 3
       && plan.encodedFrames > 60 && plan.encoderArguments != nil,
       "recording: only what a cut, the caption or the zoom touches is "
       "encoded (%s)", [[plan summary] UTF8String]);
  CheckFilm("recording", demo, VEExportPurposeScreen, plan.encodedFrames,
            @"avc1", NO);
}

static VECopyPlan *PlanFor(VEProject *project, VEExportPurpose purpose)
{
  VEExportSettings *settings =
    [VEExportSettings settingsForPurpose: purpose project: project];
  settings.codec = codec;
  return PlanOf(project, settings);
}

static NSArray<NSString *> *Leftovers(void)
{
  NSMutableArray *found = [NSMutableArray array];
  for (NSString *name in [[NSFileManager defaultManager]
                           contentsOfDirectoryAtPath: dir error: NULL])
    if ([name hasPrefix: @"."] || [name rangeOfString: @"left"].location == 0)
      [found addObject: name];
  return found;
}

/* A file whose parameter sets our encoder does not write: its colour
 * planes are quantized as no setting of ours has them. */
static NSString *Foreign(void)
{
  return Small(@"foreign.mp4", @"-c:v libx264 -preset veryfast -crf 20 "
               @"-g 30 -x264-params chroma-qp-offset=3");
}

static void CheckOtherEncoders(void)
{
  VEProject *trimmed = Film();
  Add(trimmed, Foreign(), 1.4, 9.7);
  VECopyPlan *plan = PlanFor(trimmed, VEExportPurposeBest);
  PASS(plan.copiedFrames == 0
       && [plan.reason rangeOfString: @"parameter sets"].location != NSNotFound,
       "foreign: frames of ours do not go among those of an encoder that "
       "ours cannot continue (%s)", [plan.reason UTF8String]);
  Run run = Export(trimmed, VEExportPurposeBest, YES, @"foreign-out.mp4");
  PASS(run.path != nil && run.encoded == run.frames
       && [Tag(run.path) isEqualToString: @"avc1"],
       "foreign: the film is rendered whole (%ld of %ld, %s, %s)",
       run.encoded, run.frames, [Tag(run.path ?: @"") UTF8String],
       [run.error ?: @"-" UTF8String]);

  VEProject *aligned = Film();
  Add(aligned, Foreign(), 2.0, 9.0);
  Add(aligned, Foreign(), 1.0, 3.0);
  CheckFilm("aligned", aligned, VEExportPurposeBest, 0, @"avc1", YES);

  /* Asked for: parameter sets that change on the way. */
  [[NSUserDefaults standardUserDefaults] setBool: YES
                                          forKey: @"SmartCopyMixesEncoders"];
  plan = PlanFor(trimmed, VEExportPurposeBest);
  PASS(plan.copiedFrames > 200 && plan.needsParameterSetsInStream,
       "mixed: with the default set they do (%s)",
       [[plan summary] UTF8String]);
  CheckFilm("mixed", trimmed, VEExportPurposeBest, plan.encodedFrames,
            @"avc3", YES);
  [[NSUserDefaults standardUserDefaults]
    removeObjectForKey: @"SmartCopyMixesEncoders"];

  /* Key pictures that later pictures are shown before. */
  NSString *open = Small(@"open.mp4", @"-c:v libx264 -preset veryfast "
                         @"-crf 20 -g 30 -x264-params open-gop=1");
  VEProject *whole = Film();
  Add(whole, open, 0.0, 12.0);
  plan = PlanFor(whole, VEExportPurposeBest);
  Run run2 = Export(whole, VEExportPurposeBest, YES, @"open-out.mp4");
  PASS(plan.copiedFrames == 0 && run2.path != nil
       && run2.encoded == run2.frames
       && [plan.reason rangeOfString: @"open group"].location != NSNotFound,
       "open: a file with open groups, which a strict player cannot jump "
       "into, is rendered (%s)", [plan.reason UTF8String]);
}

static void CheckHEVC(void)
{
  NSString *file = Small(@"hevc.mp4", @"-c:v libx265 -preset ultrafast "
    @"-x265-params log-level=error:open-gop=0:keyint=30:min-keyint=30:"
    @"scenecut=0 -crf 24 -tag:v hvc1");
  codec = VEExportCodecH265;
  VEProject *aligned = Film();
  Add(aligned, file, 2.0, 9.0);
  Add(aligned, file, 0.0, 3.0);
  CheckFilm("hevc", aligned, VEExportPurposeBest, 0, @"hvc1", YES);

  VEProject *trimmed = Film();
  Add(trimmed, file, 1.4, 9.7);
  VECopyPlan *plan = PlanFor(trimmed, VEExportPurposeBest);
  Run run = Export(trimmed, VEExportPurposeBest, YES, @"hevc-trimmed.mp4");
  PASS(plan.copiedFrames == 0 && run.path != nil
       && run.encoded == run.frames,
       "hevc: a cut inside a group makes the film be rendered whole (%s)",
       [plan.reason UTF8String]);
  codec = VEExportCodecH264;
  PASS(PlanFor(aligned, VEExportPurposeBest).copiedFrames == 0,
       "hevc: and it is not copied into an H.264 film");
}

static void CheckBitrate(void)
{
  /* Web asks for 1000 kbit/s at this size. */
  VEProject *rich = Film();
  Add(rich, Reordered(), 0.0, 12.0);
  VECopyPlan *plan = PlanFor(rich, VEExportPurposeWeb);
  PASS(plan.copiedFrames == 0
       && [plan.reason rangeOfString: @"bits"].location != NSNotFound,
       "web: a file with more bits than Web asks for is encoded (%s)",
       [plan.reason UTF8String]);
  PASS(PlanFor(rich, VEExportPurposeBest).copiedFrames == 360
       && PlanFor(rich, VEExportPurposeScreen).copiedFrames == 360,
       "web: Best Quality and Screen Recording copy it");
  NSString *lean = Small(@"lean.mp4",
                         @"-c:v libx264 -preset veryfast -b:v 600k -g 30");
  VEProject *small = Film();
  Add(small, lean, 0.0, 12.0);
  NSString *film =
    CheckFilm("web", small, VEExportPurposeWeb, 0, @"avc1", YES);

  /* The size that the panel names is that of the copy, not of the bitrate
   * it does not use. */
  VEExportSettings *settings =
    [VEExportSettings settingsForPurpose: VEExportPurposeWeb project: small];
  double plain = [settings estimatedBytesForProject: small];
  double estimated = [VEFilmExport estimatedBytesForProject: small
                                                   settings: settings];
  double real = [[[NSFileManager defaultManager]
    attributesOfItemAtPath: film ?: @"" error: NULL] fileSize];
  PASS(fabs(estimated - real) < 0.03 * real
       && fabs(plain - real) > 0.2 * real,
       "web: the estimate is the size of the film (%.0f for %.0f bytes; "
       "the bitrates alone say %.0f)", estimated, real, plain);

  NSString *other = Small(@"other.mp4",
                          @"-c:v libx264 -preset veryfast -b:v 500k -g 30");
  VEProject *unseen = Film();
  Add(unseen, other, 0.0, 12.0);
  __block BOOL told = NO;
  id observer = [[NSNotificationCenter defaultCenter]
    addObserverForName: VEFilmExportEstimateDidChangeNotification object: nil
                 queue: nil usingBlock: ^(NSNotification *note) { told = YES; }];
  double before = [VEFilmExport estimatedBytesForProject: unseen
                                                settings: settings];
  for (int i = 0; i < 1500 && !told; i++)
    RunLoop(0.02);
  double after = [VEFilmExport estimatedBytesForProject: unseen
                                               settings: settings];
  [[NSNotificationCenter defaultCenter] removeObserver: observer];
  PASS(told && before == [settings estimatedBytesForProject: unseen]
       && after < 0.8 * before,
       "web: of a file that was not looked at yet the bitrates are taken, "
       "and the panel is told when more is known (%.0f, then %.0f)",
       before, after);
}

/* A film that comes out wrong is found before it has its name, and the
 * slow way is taken; one that is cancelled leaves nothing. */
static void CheckFailures(void)
{
  VEProject *cuts = Film();
  Add(cuts, Reordered(), 1.4, 4.7);
  Add(cuts, Reordered(), 7.3, 11.6);
  [VESmartCopy spoilNextFilm];
  Run run = Export(cuts, VEExportPurposeBest, YES, @"spoiled.mp4");
  PASS(run.path != nil && run.encoded == run.frames,
       "spoiled: a film whose copied frames are not the files' is rendered "
       "whole (%ld of %ld encoded, %s)", run.encoded, run.frames,
       [run.error ?: @"-" UTF8String]);
  Run slow = Export(cuts, VEExportPurposeBest, NO, @"spoiled-slow.mp4");
  double worst = run.path == nil || slow.path == nil ? 0.0
    : Worst(Errors(run.path, 0, slow.path, 0, run.frames));
  PASS(worst > 38.0, "spoiled: and looks like the slow export's film "
       "(%.1f dB at worst)", worst);
  PASS_EQUAL(Leftovers(), @[], "spoiled: nothing else is left");

  [[NSFileManager defaultManager] createFileAtPath:
    [dir stringByAppendingPathComponent: @"cancelled.mp4"]
    contents: [@"old" dataUsingEncoding: NSUTF8StringEncoding] attributes: nil];
  double times[] = { 0.05, 0.4, 1.2, 2.5 };
  for (int i = 0; i < 4; i++)
    {
      cancelAfter = times[i];
      NSDate *begin = [NSDate date];
      run = Export(cuts, VEExportPurposeBest, YES, @"cancelled-new.mp4");
      double took = -[begin timeIntervalSinceNow] - times[i];
      cancelAfter = 0.0;
      PASS(run.path == nil && run.error != nil,
           "cancelled after %.2f s: the export ends without a film", times[i]);
      PASS(took < 2.0 && [Leftovers() count] == 0
           && ![[NSFileManager defaultManager] fileExistsAtPath:
                 [dir stringByAppendingPathComponent: @"cancelled-new.mp4"]],
           "cancelled after %.2f s: at once, and nothing is left (%.2f s, "
           "%s)", times[i], took,
           [[Leftovers() componentsJoinedByString: @" "] UTF8String]);
    }
}

/* What the application records must be what it can copy later. */
static void CheckCapture(void)
{
  VECaptureSetup *setup = [[VECaptureSetup new] autorelease];
  setup.source = [VECaptureSource sourceWithKind: VECaptureKindArea
    frame: NSMakeRect(40, 40, W, H) name: @"Area"];
  VECaptureSession *session = [[[VECaptureSession alloc]
    initWithSetup: setup
             path: [dir stringByAppendingPathComponent: @"Captured"]]
    autorelease];
  NSError *error = nil;
  PASS([session start: &error], "capture: a recording starts (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  while ([session isRecording] && [session elapsed] < 7.0)
    [NSThread sleepForTimeInterval: 0.02];
  VERecording *recording = [session finish: &error];
  PASS(recording.picturePath != nil, "capture: and ends");
  if (recording.picturePath == nil)
    return;
  VECopySource *source = [VECopyProbe sourceForPath: recording.picturePath
                                               tool: nil];
  PASS(source.reasonAgainstCopying == nil
       && [source.codec isEqualToString: @"h264"]
       && [source.pixelFormat isEqualToString: @"yuv420p"]
       && source.rateNumerator == 30 && source.rateDenominator == 1
       && [source.colorSpace isEqualToString: @"bt709"]
       && [source.colorRange isEqualToString: @"tv"],
       "capture: its pictures are of the kind a film takes as they are, "
       "evenly spaced (%s; %s %s %ld/%ld %s %s)",
       [source.reasonAgainstCopying UTF8String], [source.codec UTF8String],
       [source.pixelFormat UTF8String], (long)source.rateNumerator,
       (long)source.rateDenominator, [source.colorSpace UTF8String],
       [source.colorRange UTF8String]);
  BOOL regular = source.frameCount > 180 && source.reorderDepth == 0;
  for (NSInteger frame = 0; frame < source.frameCount; frame++)
    regular = regular && [source canBeginAtFrame: frame] == (frame % 60 == 0)
              && [source canEndBeforeFrame: frame];
  PASS(regular, "capture: a group of pictures begins every two seconds, "
       "none is open, no picture is stored out of order (%ld pictures)",
       (long)source.frameCount);
  PASS(source.continuingEncoderArguments != nil,
       "capture: our encoder can write frames between its pictures");

  VEProject *film = Film();
  Add(film, recording.picturePath, 0.5, 3.3);
  Add(film, recording.picturePath, 3.9, 6.0);
  VECopyPlan *plan = PlanFor(film, VEExportPurposeScreen);
  PASS(plan.copiedFrames > 0 && plan.encodedFrames > 0,
       "capture: a film cut from it is mostly copied (%s)",
       [[plan summary] UTF8String]);
  CheckFilm("capture", film, VEExportPurposeScreen, plan.encodedFrames,
            @"avc1", YES);
}

/* A file made with any ffmpeg command line; %@ in it is the sound and
 * picture source of twelve seconds. */
static NSString *Made(NSString *name, NSString *size, NSString *rest)
{
  NSString *path = [dir stringByAppendingPathComponent: name];
  if (![[NSFileManager defaultManager] fileExistsAtPath: path])
    Shell(@"ffmpeg -nostdin -v error -y -f lavfi -i "
          @"testsrc2=s=%@:r=30,scroll=h=0.013:v=0.021 -f lavfi -i "
          @"\"aevalsrc=0.5*sin(2*PI*(200+60*t)*t):s=48000\" -t 12 %@ "
          @"-c:a aac -b:a 128k '%@'", size, rest, path);
  return path;
}

static void CheckRefused(const char *name, NSString *file, NSString *word)
{
  VEProject *film = Film();
  Add(film, file, 0.0, 12.0);
  VECopyPlan *plan = PlanFor(film, VEExportPurposeBest);
  Run run = Export(film, VEExportPurposeBest, YES,
                   [NSString stringWithFormat: @"%s-out.mp4", name]);
  PASS(plan.copiedFrames == 0 && run.path != nil
       && run.encoded == run.frames
       && [plan.reason rangeOfString: word].location != NSNotFound,
       "%s: nothing is copied, the film is rendered (%s)", name,
       [plan.reason UTF8String]);
}

/* What is not certain is encoded; what is copied from the file of another
 * program is as exact as from our own. */
static void CheckStrangers(void)
{
  NSString *tags = @"-pix_fmt yuv420p -colorspace bt709 -color_primaries "
    @"bt709 -color_trc bt709 -color_range tv";

  /* Pictures that come when something happened, as many recorders write
   * them: every fifth is missing here. */
  CheckRefused("variable", Made(@"variable.mkv", @"640x360", [NSString
    stringWithFormat: @"-vf \"select='mod(n,5)'\" -fps_mode vfr -c:v libx264 "
    @"-preset veryfast -g 30 %@", tags]), @"frame rate");

  /* Held upright by the player, as a telephone stores them. */
  NSString *upright = Made(@"upright.mp4", @"640x360", [NSString
    stringWithFormat: @"-c:v libx264 -preset veryfast -g 30 %@", tags]);
  NSString *turned = [dir stringByAppendingPathComponent: @"turned.mp4"];
  Shell(@"ffmpeg -nostdin -v error -y -display_rotation 90 -i '%@' -c copy "
        @"'%@'", upright, turned);
  CheckRefused("turned", turned, @"turned");

  CheckRefused("full range", Made(@"full.mp4", @"640x360",
    @"-vf scale=out_range=pc -c:v libx264 -preset veryfast -g 30 "
    @"-pix_fmt yuvj420p -colorspace bt709 -color_range pc"), @"yuvj");

  CheckRefused("ten bits", Made(@"ten.mp4", @"640x360",
    @"-c:v libx264 -preset veryfast -g 30 -pix_fmt yuv420p10le"), @"");

  CheckRefused("other size", Made(@"size.mp4", @"960x540", [NSString
    stringWithFormat: @"-c:v libx264 -preset veryfast -g 30 %@", tags]),
    @"");

  /* A file that was cut without encoding by a program that hides the
   * pictures before the cut instead of leaving them out. */
  NSString *hiding = [dir stringByAppendingPathComponent: @"hiding.mp4"];
  Shell(@"ffmpeg -nostdin -v error -y -ss 0.7 -i '%@' -t 8 -c copy '%@' 2>&1",
        Reordered(), hiding);
  NSString *hidden = Shell(@"ffprobe -v error -select_streams v "
    @"-show_entries packet=flags -of csv=p=0 '%@' | grep -c D", hiding);
  VEProject *short1 = Film();
  Add(short1, hiding, 0.0, 6.0);
  VECopyPlan *doubted = PlanFor(short1, VEExportPurposeBest);
  PASS([hidden integerValue] > 0 && doubted.copiedFrames == 0
       && [doubted.reason rangeOfString: @"edit list"].location != NSNotFound,
       "hiding: a file with %s pictures that it does not show is not "
       "copied (%s)", [hidden UTF8String], [doubted.reason UTF8String]);

  /* Two encodings in one file. */
  NSString *twice = [dir stringByAppendingPathComponent: @"twice.mkv"];
  Shell(@"cd '%@' && for q in 20 30; do ffmpeg -nostdin -v error -y -f lavfi "
        @"-i testsrc2=s=640x360:r=30 -t 6 -c:v libx264 -preset veryfast "
        @"-bf 0 -g 30 -crf $q %@ -f h264 q$q.h264; done; "
        @"cat q20.h264 q30.h264 > q.h264; ffmpeg -nostdin -v error -y -r 30 "
        @"-fflags +genpts -i q.h264 -f lavfi -i anullsrc=r=48000:cl=stereo "
        @"-t 12 -c:v copy -c:a aac twice.mkv 2>&1", dir, tags);
  CheckRefused("twice", twice, @"parameter sets");

  /* Another recorder: Matroska, which counts in milliseconds, key pictures
   * where it saw fit, five reference pictures, pictures out of order. */
  NSString *stranger = Made(@"stranger.mkv", @"640x360", [NSString
    stringWithFormat: @"-c:v libx264 -preset slow -crf 22 -refs 5 -bf 5 "
    @"-g 250 -force_key_frames 0,1.3,2.1,5.7,6.0,9.9 %@", tags]);
  VEProject *cut = Film();
  Add(cut, stranger, 0.7, 5.2);
  Add(cut, stranger, 6.4, 11.3);
  Add(cut, stranger, 2.1, 5.7);
  VECopyPlan *plan = PlanFor(cut, VEExportPurposeBest);
  PASS(plan.copiedFrames > 150 && plan.encodedFrames > 20,
       "stranger: the file of another recorder is copied between its key "
       "pictures (%s)", [[plan summary] UTF8String]);
  CheckFilm("stranger", cut, VEExportPurposeBest, plan.encodedFrames,
            @"avc1", YES);

  /* A file that does not name its colours, in a size where everything
   * takes them for the ones of the film: the copy has to look like what
   * the engine makes of it, and the film says which they are. */
  W = 1280;
  H = 720;
  NSString *silent = Made(@"untagged.mp4", @"1280x720",
    @"-c:v libx264 -preset veryfast -g 30 -pix_fmt yuv420p");
  VEProject *hd = Film();
  Add(hd, silent, 1.4, 9.7);
  plan = PlanFor(hd, VEExportPurposeBest);
  NSString *film = CheckFilm("untagged", hd, VEExportPurposeBest,
                             plan.encodedFrames, @"avc1", YES);
  PASS(plan.copiedFrames > 200
       && [Shell(@"ffprobe -v error -select_streams v -show_entries "
                 @"stream=color_space -of csv=p=0 '%@'", film ?: @"")
            isEqualToString: @"bt709"],
       "untagged: it is copied, and the film names the colours");
  W = 640;
  H = 360;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSDictionary *environment = [[NSProcessInfo processInfo] environment];
  dir = [[NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-copy-%d", (int)getpid()]] retain];
  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES
                 attributes: nil error: NULL];
  fixtures = [environment[@"VE_COPY_FIXTURES"] ?: dir retain];

  if (environment[@"VE_COPY_MEASURE"] != nil)
    Measure(environment[@"VE_COPY_MEASURE"]);
  else
    {
      NSString *only = environment[@"VE_COPY_ONLY"];
      if (only == nil || [only isEqualToString: @"copies"])
        CheckCopies();
      if (only == nil || [only isEqualToString: @"recording"])
        CheckRecording();
      if (only == nil || [only isEqualToString: @"others"])
        CheckOtherEncoders();
      if (only == nil || [only isEqualToString: @"hevc"])
        CheckHEVC();
      if (only == nil || [only isEqualToString: @"bitrate"])
        CheckBitrate();
      if (only == nil || [only isEqualToString: @"failures"])
        CheckFailures();
      if (only == nil || [only isEqualToString: @"capture"])
        CheckCapture();
      if (only == nil || [only isEqualToString: @"strangers"])
        CheckStrangers();
    }

  if (environment[@"VE_COPY_KEEP"] == nil)
    [fm removeItemAtPath: dir error: NULL];
  else
    printf("kept %s\n", [dir UTF8String]);
  [arp release];
  return 0;
}
