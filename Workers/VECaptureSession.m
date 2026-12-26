/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECaptureSession.h"
#import "VEBuildOptions.h"
#if VE_UPLOAD
#import "VELiveFeed.h"
#endif
#import "VECaptureProcess.h"
#import "VECaptureTools.h"
#import "VEInputEvents.h"
#import "VEToolLocator.h"
#import "VEXConnection.h"

#include <math.h>
#include <signal.h>
#include <unistd.h>

NSString * const VECaptureErrorDomain = @"VECaptureErrorDomain";

/* In the file that says what is in the folder of a running recording. */
static NSString * const kProcess = @"process";
static NSString * const kStarts = @"starts";
static NSString * const kEnds = @"ends";
static NSString * const kRate = @"frames-per-second";
/* Files that may lack their end, since FFmpeg did not end properly. */
static NSString * const kBroken = @"broken";
static NSString * const kPictureName = @"picture-name";

static NSString * const kFolderExtension = @"recording";
static NSString * const kPicture = @"picture";
static NSString * const kVoice = @"voice";
static NSString * const kComputerSound = @"computer-sound";

static NSError *CaptureError(NSString *message)
{
  return [NSError errorWithDomain: VECaptureErrorDomain
                             code: 1
                         userInfo: @{ NSLocalizedDescriptionKey: message }];
}

static double Now(void)
{
  return [[NSDate date] timeIntervalSince1970];
}

static NSString *PartPath(NSString *folder, int number, NSString *what)
{
  return [folder stringByAppendingPathComponent:
    [NSString stringWithFormat: @"%d-%@.%@", number, what,
              [what isEqualToString: kPicture] ? @"mkv" : @"mka"]];
}

@implementation VERecording

@synthesize picturePath = _picturePath;
@synthesize voicePath = _voicePath;
@synthesize computerSoundPath = _computerSoundPath;
@synthesize eventsPath = _eventsPath;
@synthesize duration = _duration;
@synthesize showsKeys = _showsKeys;
@synthesize showsClicks = _showsClicks;
@synthesize problem = _problem;

- (void)dealloc
{
  [_picturePath release];
  [_voicePath release];
  [_computerSoundPath release];
  [_eventsPath release];
  [_problem release];
  [super dealloc];
}

- (NSArray<NSString *> *)mediaPaths
{
  NSMutableArray *paths = [NSMutableArray array];
  if (_picturePath != nil)
    [paths addObject: _picturePath];
  if (_voicePath != nil)
    [paths addObject: _voicePath];
  if (_computerSoundPath != nil)
    [paths addObject: _computerSoundPath];
  return paths;
}

@end

@implementation VECaptureSession
{
  VECaptureSetup *_setup;
  NSString *_path;
  NSString *_folder;
  VECaptureProcess *_part;
  NSMutableArray<NSNumber *> *_starts;
  NSMutableArray<NSNumber *> *_ends;
  BOOL _paused;
  BOOL _broken;
  NSPoint _origin;
  /* When FFmpeg was told; 0 when the window never moved. */
  double _movedAt;
#if VE_UPLOAD
  /* Counts the pauses, for the still picture of a feed. */
  int _stills;
#endif
}

@synthesize isPaused = _paused;

+ (double)leadIn
{
  return 1.0;
}

#pragma mark - What FFmpeg is asked for

/* Numbers with a point, whatever the user's locale says. */
static NSString *Number(double value)
{
  char text[64];
  snprintf(text, sizeof(text), "%.6f", value);
  char *comma = strchr(text, ',');
  if (comma != NULL)
    *comma = '.';
  return [NSString stringWithUTF8String: text];
}

/* The colors in the way of high definition video, and marked as such: the
 * converter would otherwise use the numbers of standard definition, and
 * every player and editor that expects the others shifts the colors. */
static NSString * const kToVideoColors =
  @"scale=out_color_matrix=bt709:out_range=tv,format=yuv420p";

/* Pictures on a regular grid of frames that begins with the film. The
 * grabber works at its own beat somewhere between two frames of the grid;
 * the whole of it is moved onto the grid once instead of rounding every
 * picture, which doubles and drops frames when the beat is half a frame
 * off. Downwards, since a change is half a frame old on average when it is
 * grabbed.
 * What was grabbed before the film began is dropped first. On a busy machine
 * there may be no other picture for a second, and that one would stand in for
 * them: with the number of the countdown in it. */
+ (NSString *)gridAtRate:(int)rate
{
  return [NSString stringWithFormat:
    @"select=gte(t\\,0),setpts=PTS+(floor(STARTT*%d)/%d-STARTT)/TB,fps=%d:start_time=0",
    rate, rate, rate];
}

/* The first times that a sound server gives are off by some hundredths of a
 * second, so what comes before the film is mostly left out.
 * A busy machine loses pieces of sound, often of 20 or 50 ms. Silence takes
 * the place of one that long at once; by speeding up and slowing down alone
 * the voice would be off for ten seconds and more after each. What is left,
 * and the clock of the sound card, is corrected by at most one percent. */
+ (NSString *)soundFilter
{
  return @"aselect=gte(t\\,-0.3),"
         @"aresample=async=480:min_hard_comp=0.03:first_pts=0";
}

+ (NSArray<NSString *> *)pictureInputForSetup:(VECaptureSetup *)setup
{
  VECaptureSource *source = setup.source;
  NSString *rate = [NSString stringWithFormat: @"%d", setup.framesPerSecond];
  if (source.kind == VECaptureKindCamera)
    return @[ @"-f", @"v4l2", @"-ts", @"abs", @"-i", source.device ];

  NSMutableArray *arguments = [NSMutableArray arrayWithObjects:
    @"-f", @"x11grab", @"-framerate", rate,
    @"-draw_mouse", setup.showsPointer ? @"1" : @"0", nil];
  /* A window can go anywhere, so all of the screen is read for it. */
  if (source.window == 0 && !NSIsEmptyRect(source.frame))
    [arguments addObjectsFromArray: @[
      @"-video_size", [NSString stringWithFormat: @"%.0fx%.0f",
                                NSWidth(source.frame),
                                NSHeight(source.frame)],
      @"-grab_x", [NSString stringWithFormat: @"%.0f", NSMinX(source.frame)],
      @"-grab_y", [NSString stringWithFormat: @"%.0f", NSMinY(source.frame)]
    ]];
  [arguments addObjectsFromArray: @[ @"-i", source.device ]];
  return arguments;
}

/* FFmpeg takes one command from its keyboard in a tenth of a second, and a
 * window moves in two directions. So the top travels in the fraction of the
 * left, which is rounded away, and is read from there. */
static NSString *Place(NSPoint origin)
{
  return [NSString stringWithFormat: @"%.0f.%05.0f", origin.x, origin.y];
}
static NSString * const kTopFromPlace = @"(x-floor(x))*100000";
/* More often than this and the commands would queue up, and the picture
 * would follow seconds later. */
static const double kBetweenMoves = 0.15;

+ (NSString *)pictureFilterForSetup:(VECaptureSetup *)setup
{
  VECaptureSource *source = setup.source;
  NSString *crop = source.window != 0
    ? [NSString stringWithFormat: @"crop=%.0f:%.0f:%@:%@,",
                NSWidth(source.frame), NSHeight(source.frame),
                Place(source.frame.origin), kTopFromPlace]
    : source.kind == VECaptureKindScreen && NSIsEmptyRect(source.frame)
      ? @"crop=trunc(iw/2)*2:trunc(ih/2)*2:0:0," : @"";
  return [NSString stringWithFormat: @"%@%@,%@", crop,
                   [self gridAtRate: setup.framesPerSecond], kToVideoColors];
}

+ (NSArray<NSString *> *)argumentsForSetup:(VECaptureSetup *)setup
                                startingAt:(double)epoch
                                    number:(int)number
                                  inFolder:(NSString *)folder
{
  /* Everything counts from the beginning of the film. */
  NSString *offset = [@"-" stringByAppendingString: Number(epoch)];
  NSArray *timing = @[ @"-thread_queue_size", @"1024",
                       @"-itsoffset", offset ];
  NSMutableArray *arguments = [NSMutableArray arrayWithObjects:
    @"-hide_banner", @"-loglevel", @"warning", @"-stats_period", @"0.05",
    @"-nostats", @"-y", @"-copyts", nil];

  BOOL hasPicture = setup.source.kind != VECaptureKindAudio;
  int input = 0;
  if (hasPicture)
    {
      [arguments addObjectsFromArray: timing];
      [arguments addObjectsFromArray: [self pictureInputForSetup: setup]];
      input++;
    }
  NSMutableArray *sounds = [NSMutableArray array];
  if (setup.microphone != nil)
    [sounds addObject: @[ setup.microphone, kVoice ]];
  if (setup.computerSound != nil)
    [sounds addObject: @[ setup.computerSound, kComputerSound ]];
  for (NSArray *sound in sounds)
    {
      [arguments addObjectsFromArray: timing];
      [arguments addObjectsFromArray: [sound[0] inputArguments]];
    }

  /* A crash loses no more than the last second. */
  NSArray *container = @[ @"-cluster_time_limit", @"1000",
                          @"-flush_packets", @"1" ];
  if (hasPicture)
    {
      NSString *distance =
        [NSString stringWithFormat: @"%d", setup.framesPerSecond * 2];
      [arguments addObjectsFromArray: @[
        @"-map", @"0:v",
        @"-filter:v", [self pictureFilterForSetup: setup],
        /* Fast enough for any machine, good enough for the finest text;
         * the file is large, but it is not what is given away.
         * No pictures are held back (zerolatency): FFmpeg stops reading
         * sound that is ahead of the picture, and JACK's small buffer then
         * loses it. That tuning also marks the rate as fixed in the header,
         * which the export's encoder does not: smart copy needs the two
         * headers to be alike. */
        @"-c:v", @"libx264", @"-preset", @"ultrafast",
        @"-tune", @"zerolatency", @"-x264-params", @"force-cfr=0",
        @"-crf", @"16",
        @"-g", distance,
        @"-color_primaries", @"bt709", @"-color_trc", @"bt709",
        @"-colorspace", @"bt709", @"-color_range", @"tv" ]];
#if VE_UPLOAD
      if (setup.feed != nil)
        [arguments addObjectsFromArray: [setup.feed
          pictureOutputForFile: PartPath(folder, number, kPicture)
                     container: container startingAt: epoch]];
      else
#endif
        {
          [arguments addObjectsFromArray: container];
          [arguments addObject: PartPath(folder, number, kPicture)];
        }
    }
  BOOL measured = NO;
  NSMutableArray *numbers = [NSMutableArray array];
  for (NSArray *sound in sounds)
    {
      NSString *filter = [self soundFilter];
      if (!measured)
        filter = [NSString stringWithFormat: @"%@,%@", filter,
                           [VECaptureProcess levelFilter]];
      measured = YES;
      [arguments addObjectsFromArray: @[
        @"-map", [NSString stringWithFormat: @"%d:a", input],
        @"-filter:a", filter, @"-c:a", @"flac" ]];
      /* One speaker, one channel: the two capsules of a built-in microphone
       * would sound like a stereo that is not there. */
      if ([sound[1] isEqualToString: kVoice])
        [arguments addObjectsFromArray: @[ @"-ac", @"1" ]];
      [arguments addObjectsFromArray: container];
      [arguments addObject: PartPath(folder, number, sound[1])];
      [numbers addObject: @(input)];
      input++;
    }
#if VE_UPLOAD
  if (setup.feed != nil && hasPicture)
    [arguments addObjectsFromArray: [setup.feed
      soundOutputForInputs: numbers filter: [self soundFilter]
                startingAt: epoch]];
#endif
  return arguments;
}

#pragma mark - Recording

- (instancetype)initWithSetup:(VECaptureSetup *)setup
                         path:(NSString *)path
{
  self = [super init];
  if (self != nil)
    {
      _setup = [setup retain];
      _path = [path copy];
      _folder = [[path stringByAppendingPathExtension: kFolderExtension]
                  retain];
      _starts = [NSMutableArray new];
      _ends = [NSMutableArray new];
      _origin = setup.source.frame.origin;
    }
  return self;
}

- (void)dealloc
{
  [_part askToEnd];
  [_part release];
  [_setup release];
  [_path release];
  [_folder release];
  [_starts release];
  [_ends release];
  [super dealloc];
}

- (BOOL)writeState
{
  return [@{ kProcess: @(getpid()), kStarts: _starts, kEnds: _ends,
             kRate: @(_setup.framesPerSecond), kBroken: @(_broken),
             kPictureName: _setup.source.kind == VECaptureKindCamera
               ? _(@"Camera") : _(@"Screen Recording") }
           writeToFile: [_folder stringByAppendingPathComponent:
                                   @"recording.plist"]
            atomically: YES];
}

- (NSString *)reasonAgainstStarting
{
  VECaptureSource *source = _setup.source;
  if (source == nil)
    return _(@"There is nothing to record here.");
  if ([VEToolLocator pathOfExecutable: @"ffmpeg"] == nil)
    return _(@"ffmpeg was not found. VideoEdit needs FFmpeg to record.");
  if (source.kind == VECaptureKindCamera
      && ![[NSFileManager defaultManager] fileExistsAtPath: source.device])
    return [NSString stringWithFormat: _(@"The camera %@ is not there."),
                     source.device];
  if (source.kind == VECaptureKindAudio && _setup.microphone == nil
      && _setup.computerSound == nil)
    return _(@"Audio Only needs a microphone or the computer sound.");
  if ((source.kind == VECaptureKindWindow || source.kind == VECaptureKindArea)
      && NSIsEmptyRect(source.frame))
    return _(@"No window and no area was chosen.");
  return nil;
}

- (BOOL)launchPart:(NSError **)error
{
  /* First: it takes a moment, and the lead-in counts from now. */
  [self endStill];
  double start = Now() + [VECaptureSession leadIn];
  int number = (int)[_starts count] + 1;
  VECaptureProcess *part = [VECaptureProcess new];
#if VE_UPLOAD
  /* Should this application die, FFmpeg still has to come to its end. */
  part.orphanPipes = [_setup.feed inputPaths];
#endif
  VECaptureSource *source = _setup.source;
  if (source.window != 0)
    {
      VECaptureSource *moved =
        [VECaptureSource sourceWithKind: source.kind
                                  frame: (NSRect){ _origin,
                                                   source.frame.size }
                                   name: source.name];
      moved.window = source.window;
      _setup.source = moved;
    }
  BOOL launched =
    [part launch: [VECaptureSession argumentsForSetup: _setup
                                           startingAt: start
                                               number: number
                                             inFolder: _folder]
             log: [_folder stringByAppendingPathComponent: @"ffmpeg.log"]];
  /* A device that cannot be opened makes FFmpeg give up at once; say so
   * now rather than when the user stops a recording that never ran. */
  if (launched)
    [NSThread sleepForTimeInterval: 0.4];
  if (!launched || [part hasEnded])
    {
      if (error)
        *error = CaptureError([self failureReason]);
      [part askToEnd];
      [part release];
      return NO;
    }
  @synchronized (self)
    {
      [_part release];
      _part = part;
    }
  [_starts addObject: @(start)];
  _paused = NO;
  return [self writeState];
}

- (BOOL)start:(NSError **)error
{
  NSString *reason = [self reasonAgainstStarting];
  if (reason != nil)
    {
      if (error)
        *error = CaptureError(reason);
      return NO;
    }
  NSFileManager *fm = [NSFileManager defaultManager];
  if (![fm createDirectoryAtPath: _folder withIntermediateDirectories: YES
                      attributes: nil error: error])
    return NO;
  if ([self launchPart: error])
    return YES;
  [fm removeItemAtPath: _folder error: NULL];
  return NO;
}

- (void)endPart
{
  if ([_ends count] == [_starts count])
    return;
  if ([_part hasEnded])
    _broken = YES;
  [_ends addObject: @(Now())];
  [_part askToEnd];
  [self writeState];
}

- (void)waitForPart
{
  [_part waitForEnd];
  if ([_part status] != 0)
    _broken = YES;
}

- (void)pause
{
  if (![self isRecording])
    return;
  [self endPart];
  _paused = YES;
#if VE_UPLOAD
  if (_setup.feed != nil && _setup.source.kind != VECaptureKindAudio)
    {
      int number;
      @synchronized (self)
        {
          number = ++_stills;
        }
      [NSThread detachNewThreadSelector: @selector(showStill:)
                               toTarget: self withObject: @(number)];
    }
#endif
}

#pragma mark - The still picture of a feed

#if VE_UPLOAD

/* Whoever reads the feed gets the last picture of the part with silence
 * while the recording is paused, so that it need not end. In a thread: the
 * part has to be complete first. */
- (void)showStill:(NSNumber *)number
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  VECaptureProcess *part;
  @synchronized (self)
    {
      part = [[_part retain] autorelease];
    }
  NSDate *patience = [NSDate dateWithTimeIntervalSinceNow: 6.0];
  while (![part hasEnded] && [patience timeIntervalSinceNow] > 0.0)
    [NSThread sleepForTimeInterval: 0.02];
  @synchronized (self)
    {
      /* Not when it went on or ended meanwhile. */
      if ([number intValue] == _stills && _paused)
        [_setup.feed
          showStillOfFile: PartPath(_folder, (int)[_starts count], kPicture)
                     size: _setup.source.frame.size
                     rate: _setup.framesPerSecond];
    }
  [pool release];
}

#endif

/* Only a build with the live stream has a feed. */
- (void)endStill
{
#if VE_UPLOAD
  if (_setup.feed == nil)
    return;
  @synchronized (self)
    {
      _stills++;
      [_setup.feed endStill];
    }
#endif
}

- (BOOL)hasEndedPart
{
  return _part == nil || [_part hasEnded];
}

- (BOOL)resume:(NSError **)error
{
  if (!_paused)
    return NO;
  /* The microphone may take only one listener. */
  [self waitForPart];
  return [self launchPart: error];
}

- (BOOL)isRecording
{
  return _part != nil && [_ends count] < [_starts count]
    && ![_part hasEnded];
}

- (BOOL)hasFailed
{
  return [_ends count] < [_starts count] && [_part hasEnded];
}

- (NSString *)failureReason
{
  NSString *log = [NSString stringWithContentsOfFile:
    [_folder stringByAppendingPathComponent: @"ffmpeg.log"]
                                            encoding: NSUTF8StringEncoding
                                               error: NULL];
  NSString *last = [[[log stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                     componentsSeparatedByString: @"\n"] lastObject];
  return [last length] > 0 ? last
    : _(@"FFmpeg ended without saying why.");
}

- (double)partOffset
{
  double sum = 0.0;
  for (NSUInteger i = 0; i + 1 < [_starts count]; i++)
    sum += MAX(0.0, [_ends[i] doubleValue] - [_starts[i] doubleValue]);
  return sum;
}

- (double)partStart
{
  return [[_starts lastObject] doubleValue];
}

- (double)elapsed
{
  if ([_starts count] == 0)
    return 0.0;
  double until = [_ends count] == [_starts count]
    ? [[_ends lastObject] doubleValue] : Now();
  return [self partOffset] + until - [self partStart];
}

- (double)level
{
  if (_part == nil || ![self isRecording])
    return -INFINITY;
  return [_part level];
}

- (BOOL)hasHeardSound
{
  return [_part soundTime] > 0.0;
}

- (BOOL)hasWritten
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *part =
    [NSString stringWithFormat: @"%lu-", (unsigned long)[_starts count]];
  for (NSString *name in [fm contentsOfDirectoryAtPath: _folder error: NULL])
    if ([name hasPrefix: part]
        && [[fm attributesOfItemAtPath:
                  [_folder stringByAppendingPathComponent: name]
                                 error: NULL] fileSize] > 0)
      return YES;
  return NO;
}

- (double)secondsSinceSound
{
  if (_part == nil || ![self isRecording])
    return 0.0;
  return Now() - MAX([_part soundTime], [self partStart]);
}

- (void)moveToOrigin:(NSPoint)origin
{
  if (_setup.source.window == 0)
    return;
  double now = [NSDate timeIntervalSinceReferenceDate];
  if (NSEqualPoints(origin, _origin)
      && (_movedAt == 0.0 || now - _movedAt < 1.0))
    return;
  if (now - _movedAt < kBetweenMoves)
    return;
  _origin = origin;
  _movedAt = now;
  /* What FFmpeg reads from its keyboard: c, then filter, time, command. */
  [_part send: [NSString stringWithFormat:
    @"ccrop -1 x %@\n", Place(origin)]];
}

- (NSString *)liveEventsPath
{
  return [_folder stringByAppendingPathComponent: @"events"];
}

- (void)waitForEnd
{
  [_part waitForEnd];
}

- (VERecording *)finish:(NSError **)error
{
  [self endStill];
  [self endPart];
  [self waitForPart];
  [self writeState];
  _paused = NO;
  return [VECaptureSession finishRecordingLeftAt: _folder error: error];
}

- (void)cancel
{
  [self endStill];
  [self endPart];
  [self waitForPart];
  _paused = NO;
  [[NSFileManager defaultManager] removeItemAtPath: _folder error: NULL];
}

#pragma mark - Joining the parts

+ (NSArray<NSString *> *)unfinishedRecordingsInFolder:(NSString *)folder
{
  NSMutableArray *found = [NSMutableArray array];
  for (NSString *name in [[NSFileManager defaultManager]
                            contentsOfDirectoryAtPath: folder error: NULL])
    {
      if (![[name pathExtension] isEqualToString: kFolderExtension])
        continue;
      NSString *path = [folder stringByAppendingPathComponent: name];
      NSDictionary *state = [NSDictionary dictionaryWithContentsOfFile:
        [path stringByAppendingPathComponent: @"recording.plist"]];
      int process = [state[kProcess] intValue];
      if (state == nil || (process > 0 && kill(process, 0) == 0))
        continue;
      [found addObject: path];
    }
  return found;
}

/* A file that was cut off gets its index and length by being copied. */
+ (BOOL)joinPicture:(NSArray<NSString *> *)parts
            lengths:(NSArray<NSNumber *> *)lengths
                 to:(NSString *)target
             folder:(NSString *)folder
{
  NSString *reason = nil;
  if ([parts count] == 1)
    return [VECaptureTools runFFmpegWithArguments:
      @[ @"-i", parts[0], @"-map", @"0", @"-c", @"copy", target ]
                                           reason: &reason];
  NSMutableString *list = [NSMutableString stringWithString:
                            @"ffconcat version 1.0\n"];
  for (NSUInteger i = 0; i < [parts count]; i++)
    [list appendFormat: @"file %@\noutpoint %@\nduration %@\n",
          [parts[i] lastPathComponent], Number([lengths[i] doubleValue]),
          Number([lengths[i] doubleValue])];
  NSString *path = [folder stringByAppendingPathComponent: @"parts"];
  if (![list writeToFile: path atomically: YES encoding: NSUTF8StringEncoding
                   error: NULL])
    return NO;
  return [VECaptureTools runFFmpegWithArguments:
    @[ @"-f", @"concat", @"-safe", @"0", @"-i", path, @"-map", @"0",
       @"-c", @"copy", target ]
                                         reason: &reason];
}

/* Each part exactly as long as its picture, so that nothing adds up: the
 * last sound is still on its way when a recording ends. Silence for a part
 * that has no such sound. FLAC loses nothing by being
 * written again. */
+ (BOOL)joinSound:(NSArray<NSString *> *)parts
          lengths:(NSArray<NSNumber *> *)lengths
               to:(NSString *)target
{
  NSMutableArray *arguments = [NSMutableArray array];
  NSMutableString *graph = [NSMutableString string];
  NSMutableString *inputs = [NSMutableString string];
  for (NSUInteger i = 0; i < [parts count]; i++)
    {
      if ([parts[i] length] > 0)
        [arguments addObjectsFromArray: @[ @"-i", parts[i] ]];
      else
        [arguments addObjectsFromArray: @[
          @"-f", @"lavfi", @"-i", @"anullsrc=r=48000:cl=stereo" ]];
      [graph appendFormat: @"[%lu:a]apad,atrim=0:%@[a%lu];",
             (unsigned long)i, Number([lengths[i] doubleValue]),
             (unsigned long)i];
      [inputs appendFormat: @"[a%lu]", (unsigned long)i];
    }
  if ([parts count] == 1)
    [graph appendFormat: @"%@anull[out]", inputs];
  else
    [graph appendFormat: @"%@concat=n=%lu:v=0:a=1[out]", inputs,
           (unsigned long)[parts count]];
  [arguments addObjectsFromArray: @[ @"-filter_complex", graph,
                                     @"-map", @"[out]", @"-c:a", @"flac",
                                     target ]];
  return [VECaptureTools runFFmpegWithArguments: arguments reason: NULL];
}

/* One picture that is complete is moved. So is one that is not when it cannot
 * be copied, on a full disk for example: it can be played all the same. */
+ (NSString *)joinParts:(NSArray<NSString *> *)parts
                lengths:(NSArray<NSNumber *> *)lengths
               pictures:(BOOL)pictures
                     to:(NSString *)target
                 folder:(NSString *)folder
                 intact:(BOOL)intact
{
  NSFileManager *fm = [NSFileManager defaultManager];
  if ([parts count] == 0 || ([parts count] == 1 && [parts[0] length] == 0))
    return nil;
  if ([parts count] == 1 && intact && pictures)
    return [fm moveItemAtPath: parts[0] toPath: target error: NULL]
      ? target : nil;
  BOOL joined = pictures
    ? [self joinPicture: parts lengths: lengths to: target folder: folder]
    : [self joinSound: parts lengths: lengths to: target];
  if (joined)
    return target;
  [fm removeItemAtPath: target error: NULL];
  if ([parts count] == 1
      && [fm moveItemAtPath: parts[0] toPath: target error: NULL])
    return target;
  return nil;
}

/* What it is comes first: a list shows only the beginning of a name. */
+ (NSString *)pathOf:(NSString *)name base:(NSString *)base
           extension:(NSString *)extension
{
  return [[base stringByDeletingLastPathComponent]
           stringByAppendingPathComponent:
    [NSString stringWithFormat: @"%@ %@.%@", name,
              [base lastPathComponent], extension]];
}

/* A microphone that was gone leaves a file with a header and nothing
 * behind it. */
/* How long each file in the folder is that has anything in it. Asked once,
 * since FFprobe has to be started for every file. */
+ (NSDictionary<NSString *, NSNumber *> *)lengthsOfFilesIn:(NSString *)folder
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableDictionary *found = [NSMutableDictionary dictionary];
  for (NSString *name in [fm contentsOfDirectoryAtPath: folder error: NULL])
    {
      NSString *path = [folder stringByAppendingPathComponent: name];
      if (![@[ @"mkv", @"mka" ] containsObject: [name pathExtension]]
          || [[fm attributesOfItemAtPath: path error: NULL] fileSize] == 0)
        continue;
      double length = [VECaptureTools lengthOfFile: path];
      if (length > 0.0)
        found[path] = @(length);
    }
  return found;
}

+ (VERecording *)finishRecordingLeftAt:(NSString *)folder
                                 error:(NSError **)error
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSDictionary *state = [NSDictionary dictionaryWithContentsOfFile:
    [folder stringByAppendingPathComponent: @"recording.plist"]];
  NSArray<NSNumber *> *starts = state[kStarts];
  NSArray<NSNumber *> *ends = state[kEnds];
  double rate = MAX(1.0, [state[kRate] doubleValue]);
  NSString *base = [folder stringByDeletingPathExtension];
  /* All parts were ended by us: their files are complete. */
  BOOL intact = [ends count] == [starts count] && ![state[kBroken] boolValue];

  NSDictionary<NSString *, NSNumber *> *files =
    [self lengthsOfFilesIn: folder];

  /* The picture leads, or for a recording without one the first sound. */
  NSArray<NSString *> *kinds = @[ kPicture, kVoice, kComputerSound ];
  NSMutableDictionary<NSString *, NSMutableArray *> *parts =
    [NSMutableDictionary dictionary];
  for (NSString *what in [kinds reverseObjectEnumerator])
    for (NSUInteger i = 0; i < [starts count]; i++)
      if (files[PartPath(folder, (int)i + 1, what)] != nil)
        parts[what] = [NSMutableArray array];
  NSString *leading = nil;
  for (NSString *what in kinds)
    if (leading == nil && parts[what] != nil)
      leading = what;

  NSMutableArray<NSNumber *> *lengths = [NSMutableArray array];
  NSMutableArray<NSNumber *> *usedStarts = [NSMutableArray array];
  double duration = 0.0;
  for (NSUInteger i = 0; leading != nil && i < [starts count]; i++)
    {
      double length =
        [files[PartPath(folder, (int)i + 1, leading)] doubleValue];
      if (length <= 0.0)
        continue;
      /* Up to the moment of the pause, in whole frames. */
      if (i < [ends count] && [starts count] > 1)
        length = MIN(length, MAX(1.0 / rate, [ends[i] doubleValue]
                                             - [starts[i] doubleValue]));
      length = MAX(1.0, round(length * rate)) / rate;
      [lengths addObject: @(length)];
      [usedStarts addObject: starts[i]];
      duration += length;
      for (NSString *what in parts)
        {
          NSString *path = PartPath(folder, (int)i + 1, what);
          [parts[what] addObject: files[path] != nil ? path : @""];
        }
    }

  VERecording *recording = [[VERecording new] autorelease];
  recording.duration = duration;
  NSString *pictureName = state[kPictureName] != nil
    ? state[kPictureName] : _(@"Screen Recording");
  NSString *picture = [self pathOf: pictureName base: base
                         extension: @"mkv"];
  recording.picturePath =
    [self joinParts: parts[kPicture] lengths: lengths pictures: YES
                 to: picture
             folder: folder intact: intact];
  recording.voicePath =
    [self joinParts: parts[kVoice] lengths: lengths pictures: NO
                 to: [self pathOf: _(@"Voice") base: base extension: @"mka"]
             folder: folder intact: intact];
  recording.computerSoundPath =
    [self joinParts: parts[kComputerSound] lengths: lengths pictures: NO
                 to: [self pathOf: _(@"Computer Sound") base: base
                        extension: @"mka"]
             folder: folder intact: intact];

  /* The folder stays when something in it could not be used. */
  if ([[recording mediaPaths] count] == 0)
    {
      if (error)
        *error = CaptureError([starts count] == 0 || [lengths count] == 0
          ? _(@"The recording is empty.")
          : [NSString stringWithFormat:
              _(@"The parts of the recording could not be joined. They are "
                @"in %@."), folder]);
      return nil;
    }
  NSString *events = [VEInputEvents pathForRecording: picture];
  if ([VEInputEvents convertLiveFile:
                       [folder stringByAppendingPathComponent: @"events"]
                              toFile: events
                              starts: usedStarts
                             lengths: lengths])
    recording.eventsPath = events;
  if ([[recording mediaPaths] count] == [parts count])
    [fm removeItemAtPath: folder error: NULL];
  else
    recording.problem = [NSString stringWithFormat:
      _(@"A part of the recording could not be completed. Its files are in "
        @"%@."), folder];
  return recording;
}

@end
