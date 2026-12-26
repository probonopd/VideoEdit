/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The copy of a recording for another program (VELiveFeed), as a live
 * stream needs it. Above all: a recording without one is asked for with
 * exactly the arguments it had before there was such a thing, and a
 * recording with one loses nothing, whatever the reader of the copy does:
 * reads, stands still, or is not there. Records on the test display only.
 * Needs DISPLAY. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEBuildOptions.h"
#if VE_UPLOAD
#import "VELiveFeed.h"
#endif
#import "VECaptureSession.h"
#import "VEToolLocator.h"
#import "NSTask+VELaunch.h"
#include <signal.h>
#include <sys/stat.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <unistd.h>

static NSString *folder;

/* What FFmpeg was asked for before feeds existed, the arguments joined
 * with "|": the whole screen with microphone and computer sound, an area
 * at 60 pictures without pointer, a window with a microphone, a camera,
 * sound alone. Never change these lines to make the test pass. */
static NSString * const kBefore0 =
    @"-hide_banner|-loglevel|warning|-stats_period|0.05|-nostats|-y|-copy"
    @"ts|-thread_queue_size|1024|-itsoffset|-1000.250000|-f|x11grab|-fram"
    @"erate|30|-draw_mouse|1|-i|:7|-thread_queue_size|1024|-itsoffset|-10"
    @"00.250000|-f|alsa|-i|headset|-thread_queue_size|1024|-itsoffset|-10"
    @"00.250000|-f|alsa|-i|speakers|-map|0:v|-filter:v|crop=trunc(iw/2)*2"
    @":trunc(ih/2)*2:0:0,select=gte(t\\,0),setpts=PTS+(floor(STARTT*30)/3"
    @"0-STARTT)/TB,fps=30:start_time=0,scale=out_color_matrix=bt709:out_r"
    @"ange=tv,format=yuv420p|-c:v|libx264|-preset|ultrafast|-tune|zerolat"
    @"ency|-x264-params|force-cfr=0|-crf|16|-g|60|-color_primaries|bt709|"
    @"-color_trc|bt709|-colorspace|bt709|-color_range|tv|-cluster_time_li"
    @"mit|1000|-flush_packets|1|/tmp/r/2-picture.mkv|-map|1:a|-filter:a|a"
    @"select=gte(t\\,-0.3),aresample=async=480:min_hard_comp=0.03:first_p"
    @"ts=0,asetnsamples=n=2400:p=0,astats=metadata=1:reset=1,ametadata=mo"
    @"de=print:key=lavfi.astats.Overall.Peak_level:file=pipe\\\\:1:direct"
    @"=1|-c:a|flac|-ac|1|-cluster_time_limit|1000|-flush_packets|1|/tmp/r"
    @"/2-voice.mka|-map|2:a|-filter:a|aselect=gte(t\\,-0.3),aresample=asy"
    @"nc=480:min_hard_comp=0.03:first_pts=0|-c:a|flac|-cluster_time_limit"
    @"|1000|-flush_packets|1|/tmp/r/2-computer-sound.mka";
static NSString * const kBefore1 =
    @"-hide_banner|-loglevel|warning|-stats_period|0.05|-nostats|-y|-copy"
    @"ts|-thread_queue_size|1024|-itsoffset|-1000.250000|-f|x11grab|-fram"
    @"erate|60|-draw_mouse|0|-video_size|640x360|-grab_x|100|-grab_y|50|-"
    @"i|%DISPLAY%|-map|0:v|-filter:v|select=gte(t\\,0),setpts=PTS+(floor("
    @"STARTT*60)/60-STARTT)/TB,fps=60:start_time=0,scale=out_color_matrix"
    @"=bt709:out_range=tv,format=yuv420p|-c:v|libx264|-preset|ultrafast|-"
    @"tune|zerolatency|-x264-params|force-cfr=0|-crf|16|-g|120|-color_pri"
    @"maries|bt709|-color_trc|bt709|-colorspace|bt709|-color_range|tv|-cl"
    @"uster_time_limit|1000|-flush_packets|1|/tmp/r/2-picture.mkv";
static NSString * const kBefore2 =
    @"-hide_banner|-loglevel|warning|-stats_period|0.05|-nostats|-y|-copy"
    @"ts|-thread_queue_size|1024|-itsoffset|-1000.250000|-f|x11grab|-fram"
    @"erate|30|-draw_mouse|1|-i|%DISPLAY%|-thread_queue_size|1024|-itsoff"
    @"set|-1000.250000|-f|alsa|-i|headset|-map|0:v|-filter:v|crop=800:600"
    @":30.00040:(x-floor(x))*100000,select=gte(t\\,0),setpts=PTS+(floor(S"
    @"TARTT*30)/30-STARTT)/TB,fps=30:start_time=0,scale=out_color_matrix="
    @"bt709:out_range=tv,format=yuv420p|-c:v|libx264|-preset|ultrafast|-t"
    @"une|zerolatency|-x264-params|force-cfr=0|-crf|16|-g|60|-color_prima"
    @"ries|bt709|-color_trc|bt709|-colorspace|bt709|-color_range|tv|-clus"
    @"ter_time_limit|1000|-flush_packets|1|/tmp/r/2-picture.mkv|-map|1:a|"
    @"-filter:a|aselect=gte(t\\,-0.3),aresample=async=480:min_hard_comp=0"
    @".03:first_pts=0,asetnsamples=n=2400:p=0,astats=metadata=1:reset=1,a"
    @"metadata=mode=print:key=lavfi.astats.Overall.Peak_level:file=pipe\\"
    @"\\:1:direct=1|-c:a|flac|-ac|1|-cluster_time_limit|1000|-flush_packe"
    @"ts|1|/tmp/r/2-voice.mka";
static NSString * const kBefore3 =
    @"-hide_banner|-loglevel|warning|-stats_period|0.05|-nostats|-y|-copy"
    @"ts|-thread_queue_size|1024|-itsoffset|-1000.250000|-f|v4l2|-ts|abs|"
    @"-i|/dev/video0|-thread_queue_size|1024|-itsoffset|-1000.250000|-f|a"
    @"lsa|-i|headset|-map|0:v|-filter:v|select=gte(t\\,0),setpts=PTS+(flo"
    @"or(STARTT*30)/30-STARTT)/TB,fps=30:start_time=0,scale=out_color_mat"
    @"rix=bt709:out_range=tv,format=yuv420p|-c:v|libx264|-preset|ultrafas"
    @"t|-tune|zerolatency|-x264-params|force-cfr=0|-crf|16|-g|60|-color_p"
    @"rimaries|bt709|-color_trc|bt709|-colorspace|bt709|-color_range|tv|-"
    @"cluster_time_limit|1000|-flush_packets|1|/tmp/r/2-picture.mkv|-map|"
    @"1:a|-filter:a|aselect=gte(t\\,-0.3),aresample=async=480:min_hard_co"
    @"mp=0.03:first_pts=0,asetnsamples=n=2400:p=0,astats=metadata=1:reset"
    @"=1,ametadata=mode=print:key=lavfi.astats.Overall.Peak_level:file=pi"
    @"pe\\\\:1:direct=1|-c:a|flac|-ac|1|-cluster_time_limit|1000|-flush_p"
    @"ackets|1|/tmp/r/2-voice.mka";
static NSString * const kBefore4 =
    @"-hide_banner|-loglevel|warning|-stats_period|0.05|-nostats|-y|-copy"
    @"ts|-thread_queue_size|1024|-itsoffset|-1000.250000|-f|alsa|-i|heads"
    @"et|-thread_queue_size|1024|-itsoffset|-1000.250000|-f|alsa|-i|speak"
    @"ers|-map|0:a|-filter:a|aselect=gte(t\\,-0.3),aresample=async=480:mi"
    @"n_hard_comp=0.03:first_pts=0,asetnsamples=n=2400:p=0,astats=metadat"
    @"a=1:reset=1,ametadata=mode=print:key=lavfi.astats.Overall.Peak_leve"
    @"l:file=pipe\\\\:1:direct=1|-c:a|flac|-ac|1|-cluster_time_limit|1000"
    @"|-flush_packets|1|/tmp/r/2-voice.mka|-map|1:a|-filter:a|aselect=gte"
    @"(t\\,-0.3),aresample=async=480:min_hard_comp=0.03:first_pts=0|-c:a|"
    @"flac|-cluster_time_limit|1000|-flush_packets|1|/tmp/r/2-computer-so"
    @"und.mka";

static NSArray<NSString *> *Before(void)
{
  return @[ kBefore0, kBefore1, kBefore2, kBefore3, kBefore4 ];
}

static VECaptureSetup *Setup(VECaptureSource *source, int rate, BOOL pointer,
                             BOOL microphone, BOOL computer)
{
  VECaptureSetup *setup = [[VECaptureSetup new] autorelease];
  setup.source = source;
  setup.framesPerSecond = rate;
  setup.showsPointer = pointer;
  if (microphone)
    setup.microphone = [VESoundInput inputWithSystem: @"alsa"
      device: @"headset" name: @"Headset" isDefault: YES];
  if (computer)
    setup.computerSound = [VESoundInput inputWithSystem: @"alsa"
      device: @"speakers" name: @"Speakers" isDefault: YES];
  return setup;
}

static NSArray<VECaptureSetup *> *Setups(void)
{
  VECaptureSource *window = [VECaptureSource
    sourceWithKind: VECaptureKindWindow frame: NSMakeRect(30, 40, 800, 600)
              name: @"W"];
  window.window = 77;
  return @[
    Setup([VECaptureSource sourceWithKind: VECaptureKindScreen device: @":7"
                                     name: @"Screen"], 30, YES, YES, YES),
    Setup([VECaptureSource sourceWithKind: VECaptureKindArea
             frame: NSMakeRect(100, 50, 640, 360) name: @"A"],
          60, NO, NO, NO),
    Setup(window, 30, YES, YES, NO),
    Setup([VECaptureSource sourceWithKind: VECaptureKindCamera
             device: @"/dev/video0" name: @"Camera"], 30, NO, YES, NO),
    Setup([VECaptureSource sourceWithKind: VECaptureKindAudio device: nil
                                     name: @"Audio"], 30, NO, YES, YES) ];
}

static NSArray *Arguments(VECaptureSetup *setup)
{
  return [VECaptureSession argumentsForSetup: setup startingAt: 1000.25
                                      number: 2 inFolder: @"/tmp/r"];
}

static void CheckSameAsBefore(void)
{
  NSString *display = [[[NSProcessInfo processInfo] environment]
                        objectForKey: @"DISPLAY"];
  NSArray *before = Before();
  NSArray *setups = Setups();
  const char *names[] = { "the whole screen", "an area", "a window",
                          "a camera", "sound alone" };
  for (NSUInteger i = 0; i < [setups count]; i++)
    {
      NSString *expected = [before[i]
        stringByReplacingOccurrencesOfString: @"%DISPLAY%"
                                  withString: display];
      NSString *now = [Arguments(setups[i]) componentsJoinedByString: @"|"];
      PASS([now isEqualToString: expected],
           "without a feed FFmpeg is asked for %s exactly as before",
           names[i]);
      if (![now isEqualToString: expected])
        printf("now:    %s\nbefore: %s\n", [now UTF8String],
               [expected UTF8String]);
    }
}

/* The rest only in a build with the live stream. */
#if VE_UPLOAD
static void CheckArgumentsWithFeed(void)
{
  NSString *place = [folder stringByAppendingPathComponent: @"args"];
  VELiveFeed *feed = [[[VELiveFeed alloc]
    initWithFolder: place hasSound: YES] autorelease];
  NSArray *setups = Setups();
  VECaptureSetup *screen = setups[0];
  NSMutableArray *plain = [[Arguments(screen) mutableCopy] autorelease];
  screen.feed = feed;
  NSMutableArray *fed = [[Arguments(screen) mutableCopy] autorelease];

  NSUInteger file = [plain indexOfObject: @"/tmp/r/2-picture.mkv"];
  NSUInteger tee = [fed indexOfObject: @"tee"];
  PASS(tee != NSNotFound && file != NSNotFound, "with a feed the picture "
       "goes through FFmpeg's tee");
  NSString *outputs = fed[tee + 1];
  PASS([outputs hasPrefix: @"[f=matroska:cluster_time_limit=1000"
                           @":flush_packets=1]/tmp/r/2-picture.mkv|"],
       "first into the same file with the same options");
  PASS([outputs rangeOfString: @"f=fifo:fifo_format=mpegts"
                               @":drop_pkts_on_overflow=1"].location
       != NSNotFound
       && [outputs rangeOfString: @":onfail=ignore]"].location != NSNotFound
       && [outputs hasSuffix: @"picture.in"],
       "then into the feed, which drops rather than waits and may fail");
  /* Everything before the picture's output, and the two sound files after
   * it, are what they were. */
  NSArray *head = [plain subarrayWithRange: NSMakeRange(0, file - 4)];
  PASS([[fed subarrayWithRange: NSMakeRange(0, file - 4)] isEqual: head],
       "the inputs, the filter and the encoder of the picture are the same");
  NSArray *tail = [plain subarrayWithRange:
    NSMakeRange(file + 1, [plain count] - file - 1)];
  NSUInteger after = tee + 2;
  PASS([fed count] >= after + [tail count]
       && [[fed subarrayWithRange: NSMakeRange(after, [tail count])]
            isEqual: tail],
       "and so are the two files of the sound");
  NSArray *rest = [fed subarrayWithRange:
    NSMakeRange(after + [tail count], [fed count] - after - [tail count])];
  NSString *mix = [rest containsObject: @"-filter_complex"]
    ? rest[[rest indexOfObject: @"-filter_complex"] + 1] : @"";
  PASS([mix hasPrefix: @"[1:a]aselect"]
       && [mix hasSuffix: @"amix=inputs=2:normalize=0[feed]"]
       && [[rest lastObject] hasSuffix: @"sound.in"]
       && [[rest lastObject] rangeOfString:
            @"drop_pkts_on_overflow=1"].location != NSNotFound,
       "voice and computer sound are mixed for the feed only");
  PASS([[rest componentsJoinedByString: @" "] rangeOfString:
         @"output_ts_offset="].location != NSNotFound,
       "with the time of the feed");

  VECaptureSetup *audio = setups[4];
  NSArray *alone = Arguments(audio);
  audio.feed = feed;
  PASS([Arguments(audio) isEqual: alone],
       "sound alone has no feed: there is no picture to send");

  PASS([[VELiveFeed teeEscaped: @"/a b/it's [x]|y\\z"]
         isEqualToString: @"/a\\ b/it\\'s\\ \\[x\\]\\|y\\\\z"],
       "a file name is escaped for tee");
}

#pragma mark - Something that moves on the screen

static volatile BOOL drawing;

@interface Noise : NSObject
@end
@implementation Noise
/* Pictures that cannot be compressed, so that a reader that stands still
 * is noticed within seconds. */
+ (void)draw
{
  Display *display = XOpenDisplay(NULL);
  if (display == NULL)
    return;
  int screen = DefaultScreen(display);
  Window root = RootWindow(display, screen);
  GC gc = XCreateGC(display, root, 0, NULL);
  const int width = 320, height = 240;
  char *pixels = malloc(width * height * 4);
  XImage *image = XCreateImage(display, DefaultVisual(display, screen),
    DefaultDepth(display, screen), ZPixmap, 0, pixels, width, height, 32, 0);
  while (drawing)
    {
      for (int i = 0; i < width * height * 4; i++)
        pixels[i] = (char)random();
      XPutImage(display, root, gc, image, 0, 0, 100, 100, width, height);
      XFlush(display);
      usleep(30000);
    }
  XClearArea(display, root, 100, 100, width, height, False);
  XFlush(display);
  XDestroyImage(image);
  XFreeGC(display, gc);
  XCloseDisplay(display);
}
@end

#pragma mark - Recording with a reader

typedef NS_ENUM(int, Reader) { NoFeed, Reads, StandsStill, Nobody };

static NSUInteger Count(NSString *path, NSString *what)
{
  NSString *list = [folder stringByAppendingPathComponent: @"list"];
  system([[NSString stringWithFormat: @"ffprobe -v error -select_streams v "
    @"-show_entries packet=%@ -of csv=p=0 \"%@\" > \"%@\" 2>/dev/null", what,
    path, list] UTF8String]);
  NSString *text = [[NSString stringWithContentsOfFile: list
    encoding: NSUTF8StringEncoding error: NULL]
    stringByTrimmingCharactersInSet:
      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  return [text length] == 0 ? 0
    : [[text componentsSeparatedByString: @"\n"] count];
}

/* The span of the times of the pictures in a file, in seconds. */
static double Span(NSString *path)
{
  NSString *list = [folder stringByAppendingPathComponent: @"span"];
  system([[NSString stringWithFormat: @"ffprobe -v error -select_streams v "
    @"-show_entries packet=pts_time -of csv=p=0 \"%@\" > \"%@\" 2>/dev/null",
    path, list] UTF8String]);
  NSArray *lines = [[[NSString stringWithContentsOfFile: list
    encoding: NSUTF8StringEncoding error: NULL]
    stringByTrimmingCharactersInSet:
      [NSCharacterSet whitespaceAndNewlineCharacterSet]]
    componentsSeparatedByString: @"\n"];
  double least = 1e18, most = -1e18;
  for (NSString *line in lines)
    {
      if ([line length] == 0)
        continue;
      least = MIN(least, [line doubleValue]);
      most = MAX(most, [line doubleValue]);
    }
  return most > least ? most - least : 0.0;
}

static NSTask *StartReader(VELiveFeed *feed, NSString *into)
{
  NSTask *task = [[NSTask new] autorelease];
  [task setLaunchPath: [VEToolLocator pathOfExecutable: @"ffmpeg"]];
  [task setArguments: @[ @"-hide_banner", @"-loglevel", @"error", @"-y",
                         @"-f", @"mpegts", @"-i", feed.picturePath,
                         @"-c", @"copy", @"-copyts", into ]];
  [task setStandardInput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  [task launchRegistered];
  return task;
}

static void Record(Reader reader, const char *name, NSString *place)
{
  NSString *private = [place stringByAppendingPathComponent: @"feed"];
  VELiveFeed *feed = nil;
  NSTask *task = nil;
  NSString *copy = [place stringByAppendingPathComponent: @"copy.mkv"];
  NSError *error = nil;
  [[NSFileManager defaultManager] createDirectoryAtPath: place
    withIntermediateDirectories: YES attributes: nil error: NULL];
  if (reader != NoFeed)
    {
      feed = [[[VELiveFeed alloc] initWithFolder: private hasSound: NO]
               autorelease];
      /* So that it is full within the seconds of this test. */
      feed.room = 1024 * 1024;
      PASS([feed open: &error], "%s: the feed opens (%s)", name,
           error ? [[error localizedDescription] UTF8String] : "-");
      struct stat info;
      PASS(stat([private fileSystemRepresentation], &info) == 0
           && (info.st_mode & 0777) == 0700
           && stat([feed.picturePath fileSystemRepresentation], &info) == 0
           && S_ISFIFO(info.st_mode) && (info.st_mode & 0777) == 0600,
           "%s: in a folder and through pipes of the user alone", name);
      if (reader != Nobody)
        task = StartReader(feed, copy);
    }
  VECaptureSource *area =
    [VECaptureSource sourceWithKind: VECaptureKindArea
                              frame: NSMakeRect(100, 100, 320, 240)
                               name: @"Area"];
  VECaptureSetup *setup = Setup(area, 30, NO, NO, NO);
  setup.feed = feed;
  VECaptureSession *session = [[[VECaptureSession alloc]
    initWithSetup: setup
             path: [place stringByAppendingPathComponent: @"Film"]]
    autorelease];
  PASS([session start: &error], "%s: recording starts (%s)", name,
       error ? [[error localizedDescription] UTF8String] : "-");
  while ([session elapsed] < 1.0)
    [NSThread sleepForTimeInterval: 0.01];
  if (reader == StandsStill)
    kill([task processIdentifier], SIGSTOP);
  while ([session elapsed] < 5.0)
    [NSThread sleepForTimeInterval: 0.01];
  NSDate *asked = [NSDate date];
  VERecording *recording = [session finish: &error];
  double took = -[asked timeIntervalSinceNow];
  PASS(recording != nil && took < 2.5,
       "%s: it ends when asked, in %.2f s", name, took);
  NSUInteger frames = Count(recording.picturePath, @"pts_time");
  PASS(recording.duration > 4.95 && recording.duration < 5.3
       && fabs(frames / 30.0 - recording.duration) < 0.05,
       "%s: every picture of the 5 s is in the file (%lu, %.2f s)", name,
       (unsigned long)frames, recording.duration);
  if (reader == Reads)
    PASS([feed bytesDropped] == 0 && [feed bytesPassed] > 1000000,
         "%s: all of it was handed on (%llu bytes, %llu dropped)", name,
         [feed bytesPassed], [feed bytesDropped]);
  if (reader == StandsStill || reader == Nobody)
    PASS([feed bytesDropped] > 1000000,
         "%s: what was not taken was dropped (%llu bytes)", name,
         [feed bytesDropped]);
  if (task != nil)
    {
      kill([task processIdentifier], SIGCONT);
      [feed close];
      NSDate *patience = [NSDate dateWithTimeIntervalSinceNow: 5.0];
      while ([task isRunning] && [patience timeIntervalSinceNow] > 0)
        [NSThread sleepForTimeInterval: 0.05];
      PASS(![task isRunning], "%s: the reader comes to its end when the "
           "feed is closed", name);
      if ([task isRunning])
        [task terminate];
    }
  if (reader == Reads)
    {
      NSUInteger copied = Count(copy, @"pts_time");
      PASS(copied >= 145, "%s: the reader got the pictures (%lu)", name,
           (unsigned long)copied);
    }
  [feed close];
  PASS(feed == nil
       || ![[NSFileManager defaultManager] fileExistsAtPath: feed.picturePath],
       "%s: no pipe is left", name);
}

/* In a pause the reader gets a still picture, and the times go on. */
static void CheckPause(void)
{
  NSString *place = [folder stringByAppendingPathComponent: @"pause it's"];
  NSString *copy = [place stringByAppendingPathComponent: @"copy.mkv"];
  NSError *error = nil;
  VELiveFeed *feed = [[[VELiveFeed alloc]
    initWithFolder: [place stringByAppendingPathComponent: @"feed [1]"]
          hasSound: NO] autorelease];
  PASS([feed open: &error], "a feed in a folder with an odd name opens");
  PASS([feed showStillOfFile: nil size: NSMakeSize(320, 240) rate: 30]
       && [feed showsStill], "black is sent before the film begins");
  NSTask *task = StartReader(feed, copy);
  [NSThread sleepForTimeInterval: 1.5];
  VECaptureSource *area =
    [VECaptureSource sourceWithKind: VECaptureKindArea
                              frame: NSMakeRect(100, 100, 320, 240)
                               name: @"Area"];
  VECaptureSetup *setup = Setup(area, 30, NO, NO, NO);
  setup.feed = feed;
  VECaptureSession *session = [[[VECaptureSession alloc]
    initWithSetup: setup
             path: [place stringByAppendingPathComponent: @"Film"]]
    autorelease];
  PASS([session start: &error], "recording starts (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  PASS(![feed showsStill], "and the black ends");
  while ([session elapsed] < 2.0)
    [NSThread sleepForTimeInterval: 0.01];
  [session pause];
  NSDate *patience = [NSDate dateWithTimeIntervalSinceNow: 4.0];
  while (![feed showsStill] && [patience timeIntervalSinceNow] > 0)
    [NSThread sleepForTimeInterval: 0.05];
  PASS([feed showsStill], "in a pause the last picture is sent");
  [NSThread sleepForTimeInterval: 3.0];
  PASS([session resume: &error] && ![feed showsStill],
       "until the recording goes on");
  while ([session elapsed] < 4.0)
    [NSThread sleepForTimeInterval: 0.01];
  VERecording *recording = [session finish: &error];
  double all = [feed time];
  PASS(recording != nil && fabs(recording.duration - 4.0) < 0.25
       && ![feed showsStill],
       "the film has its 4 s without the pause (%.2f s)",
       recording.duration);
  [feed close];
  patience = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  while ([task isRunning] && [patience timeIntervalSinceNow] > 0)
    [NSThread sleepForTimeInterval: 0.05];
  if ([task isRunning])
    [task terminate];
  double span = Span(copy);
  NSUInteger copied = Count(copy, @"pts_time");
  PASS(span > all - 2.5 && span < all + 0.5,
       "the reader's times go from the black to the end (%.1f of %.1f s)",
       span, all);
  /* 1.5 s black, 2 s film, 3 s still, 2 s film; between them about a
   * second each time in which FFmpeg starts. */
  PASS(copied > (NSUInteger)((all - 4.0) * 30),
       "with pictures all the way (%lu)", (unsigned long)copied);
}

/* The application dies while it records with a feed: nobody reads the
 * pipes any more, and FFmpeg must still come to its end. This tool starts
 * itself a second time to be that application. */
static void BeTheApplication(NSString *place)
{
  VELiveFeed *feed = [[VELiveFeed alloc]
    initWithFolder: [place stringByAppendingPathComponent: @"feed"]
          hasSound: NO];
  [feed open: NULL];
  VECaptureSource *area =
    [VECaptureSource sourceWithKind: VECaptureKindArea
                              frame: NSMakeRect(100, 100, 320, 240)
                               name: @"Area"];
  VECaptureSetup *setup = Setup(area, 30, NO, NO, NO);
  setup.feed = feed;
  VECaptureSession *session = [[VECaptureSession alloc]
    initWithSetup: setup
             path: [place stringByAppendingPathComponent: @"Film"]];
  [session start: NULL];
  for (;;)
    pause();
}

static int Running(NSString *place)
{
  int count = 0;
  for (NSString *name in [[NSFileManager defaultManager]
         contentsOfDirectoryAtPath: @"/proc" error: NULL])
    {
      if ([name intValue] <= 0 || [name intValue] == getpid())
        continue;
      NSData *data = [NSData dataWithContentsOfFile:
        [NSString stringWithFormat: @"/proc/%@/cmdline", name]];
      if (data != nil
          && [data rangeOfData: [place dataUsingEncoding: NSUTF8StringEncoding]
                       options: 0
                         range: NSMakeRange(0, [data length])].location
               != NSNotFound
          && [data rangeOfData: [@"ffmpeg" dataUsingEncoding:
                                             NSUTF8StringEncoding]
                       options: 0
                         range: NSMakeRange(0, [data length])].location
               != NSNotFound)
        count++;
    }
  return count;
}

static void CheckDeath(const char *tool)
{
  NSString *place = [folder stringByAppendingPathComponent: @"death"];
  [[NSFileManager defaultManager] createDirectoryAtPath: place
    withIntermediateDirectories: YES attributes: nil error: NULL];
  NSTask *application = [[NSTask new] autorelease];
  [application setLaunchPath: [NSString stringWithUTF8String: tool]];
  [application setArguments: @[ @"application", place ]];
  [application launchRegistered];
  for (int i = 0; i < 100 && Running(place) == 0; i++)
    [NSThread sleepForTimeInterval: 0.1];
  [NSThread sleepForTimeInterval: 3.0];
  PASS(Running(place) > 0, "an application records with a feed");
  kill([application processIdentifier], SIGKILL);
  [application waitUntilExit];
  NSDate *patience = [NSDate dateWithTimeIntervalSinceNow: 15.0];
  while (Running(place) > 0 && [patience timeIntervalSinceNow] > 0)
    [NSThread sleepForTimeInterval: 0.1];
  PASS(Running(place) == 0,
       "killed, its FFmpeg ends by itself in %.1f s although nobody reads "
       "the feed any more", 15.0 - [patience timeIntervalSinceNow]);
  NSString *film = nil;
  for (NSString *name in [[NSFileManager defaultManager]
         subpathsAtPath: place])
    if ([name hasSuffix: @"picture.mkv"])
      film = [place stringByAppendingPathComponent: name];
  PASS(film != nil && Count(film, @"pts_time") > 60,
       "and what was recorded until then can be read (%lu pictures)",
       (unsigned long)(film ? Count(film, @"pts_time") : 0));
}
#endif

int main(int argc, char **argv)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
#if VE_UPLOAD
  if (argc == 3 && strcmp(argv[1], "application") == 0)
    BeTheApplication([NSString stringWithUTF8String: argv[2]]);
#endif
  folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-feed-%d", (int)getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath: folder
                            withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  CheckSameAsBefore();
#if VE_UPLOAD
  CheckArgumentsWithFeed();
  drawing = YES;
  [NSThread detachNewThreadSelector: @selector(draw) toTarget: [Noise class]
                         withObject: nil];
  Record(NoFeed, "without a feed",
         [folder stringByAppendingPathComponent: @"a"]);
  Record(Reads, "a reader that reads",
         [folder stringByAppendingPathComponent: @"b"]);
  Record(StandsStill, "a reader that stands still",
         [folder stringByAppendingPathComponent: @"c"]);
  Record(Nobody, "no reader",
         [folder stringByAppendingPathComponent: @"d"]);
  CheckPause();
  CheckDeath(argv[0]);
  drawing = NO;
  [NSThread sleepForTimeInterval: 0.2];
#endif
  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [arp release];
  return 0;
}
