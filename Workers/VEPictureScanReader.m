/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEPictureScanReader.h"
#import "VEBackgroundTask.h"
#import "VEToolLocator.h"
#import "NSTask+VELaunch.h"

#include <errno.h>
#include <math.h>
#include <poll.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* The longer side of the small pictures: a letter on the screen still leaves
 * a trace, and a Full HD picture is divided by exactly four. */
static const int kLongSide = 480;
/* So much of a film is read by one pair of programs. */
static const double kPieceSeconds = 120.0;
/* FFmpeg refuses an expression with more than a hundred terms. */
static const int kPieceRanges = 80;
static const int kLongestLine = 4096;

NSError *VEScanError(NSString *path, NSString *format)
{
  return [NSError errorWithDomain: NSCocoaErrorDomain
                             code: NSFileReadUnknownError
                         userInfo: @{ NSLocalizedDescriptionKey:
    [NSString stringWithFormat: format, [path lastPathComponent]] }];
}

static NSTask *LowPriorityTask(NSArray<NSString *> *command)
{
  NSTask *process = [[NSTask new] autorelease];
  [process setLaunchPath: [VEToolLocator pathOfExecutable: @"nice"]];
  NSMutableArray *arguments = [NSMutableArray arrayWithObjects:
    @"-n", @"10", [VEToolLocator pathOfExecutable: command[0]], nil];
  [arguments addObjectsFromArray:
    [command subarrayWithRange: NSMakeRange(1, [command count] - 1)]];
  [process setArguments: arguments];
  [process setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  return process;
}

BOOL VEScanRun(NSArray<NSString *> *command, NSArray<NSString *> *feeder,
               VEBackgroundTask *task,
               void (^output)(const char *bytes, size_t length),
               void (^line)(const char *line))
{
  NSTask *process = LowPriorityTask(command);
  NSPipe *pipe = [NSPipe pipe], *errors = [NSPipe pipe];
  [process setStandardOutput: pipe];
  if (line != nil)
    [process setStandardError: errors];
  NSTask *feeding = nil;
  if (feeder != nil)
    {
      /* The reader first: launching it writes a line into its input. */
      NSPipe *between = [NSPipe pipe];
      [process setStandardInput: between];
      [process launchRegistered];
      feeding = LowPriorityTask(feeder);
      [feeding setStandardOutput: between];
      [feeding launchRegistered];
    }
  else
    [process launchRegistered];

  struct pollfd files[2] = {
    { [[pipe fileHandleForReading] fileDescriptor], POLLIN, 0 },
    { line != nil ? [[errors fileHandleForReading] fileDescriptor] : -1,
      POLLIN, 0 }
  };
  char *buffer = malloc(1 << 16);
  char *texts = malloc(1 << 16);
  char text[kLongestLine];
  size_t used = 0;
  while (files[0].fd >= 0 || files[1].fd >= 0)
    {
      if ([task isCancelled])
        break;
      int ready = poll(files, 2, 200);
      if (ready < 0 && errno != EINTR)
        break;
      if (ready <= 0)
        continue;
      ssize_t got = 0;
      if (files[0].fd >= 0 && files[0].revents != 0)
        {
          got = read(files[0].fd, buffer, 1 << 16);
          if (got <= 0)
            files[0].fd = -1;
          /* A line about these bytes was written before them. */
          files[1].revents = 0;
          if (files[1].fd >= 0)
            poll(files + 1, 1, 0);
        }
      if (files[1].fd >= 0 && files[1].revents != 0)
        {
          ssize_t letters = read(files[1].fd, texts, 1 << 16);
          if (letters <= 0)
            files[1].fd = -1;
          for (ssize_t i = 0; i < letters; i++)
            if (texts[i] == '\n')
              {
                text[used] = '\0';
                line(text);
                used = 0;
              }
            else if (used < sizeof text - 1)
              text[used++] = texts[i];
        }
      if (got > 0)
        {
          NSAutoreleasePool *pool = [NSAutoreleasePool new];
          output(buffer, got);
          [pool drain];
        }
    }
  free(buffer);
  free(texts);
  BOOL cancelled = [task isCancelled];
  if (cancelled)
    {
      [feeding terminate];
      [process terminate];
    }
  [[pipe fileHandleForReading] closeFile];
  if (line != nil)
    [[errors fileHandleForReading] closeFile];
  [process waitUntilExit];
  [feeding waitUntilExit];
  return !cancelled && [process terminationStatus] == 0;
}

static int ComparePackets(const void *a, const void *b)
{
  double x = ((const VEScanPacket *)a)->time;
  double y = ((const VEScanPacket *)b)->time;
  return x < y ? -1 : x > y;
}

/* The number after "name=" in a line of ffprobe, or NaN. */
static double Field(const char *line, const char *name)
{
  const char *found = strstr(line, name);
  if (found == NULL)
    return NAN;
  found += strlen(name);
  char *end;
  double value = strtod(found, &end);
  if (end != found && *end == '/')
    value /= strtod(end + 1, NULL);
  return end == found ? NAN : value;
}

@implementation VEPictureScanReader
{
  NSString *_path;
  VEBackgroundTask *_task;
  VEScanPacket *_packets;
  NSUInteger _count;
  /* The time stamp of the beginning of the file. */
  double _start;
  int _rotation;
  int _smallWidth, _smallHeight;
}

- (const VEScanPacket *)packets
{
  return _packets;
}

- (NSUInteger)count
{
  return _count;
}

- (instancetype)initWithPath:(NSString *)path from:(double)from to:(double)to
                        task:(VEBackgroundTask *)task error:(NSError **)error
{
  self = [super init];
  if (self == nil)
    return nil;
  _path = [path copy];
  _task = [task retain];
  if ([self readStream] && _width > 0
      && [self readPacketsFrom: from to: to > from ? to : HUGE_VAL])
    return self;
  if (error != NULL && ![task isCancelled])
    *error = VEScanError(path, _width > 0 || _width < 0
      ? _(@"%@ cannot be read.") : _(@"%@ has no picture."));
  [self release];
  return nil;
}

- (void)dealloc
{
  [_path release];
  [_task release];
  free(_packets);
  [super dealloc];
}

/* Leaves the width negative when the file is none. */
- (BOOL)readStream
{
  _width = -1;
  __block int width = 0, height = 0, rotation = 0;
  __block double start = 0.0, nominal = 0.0, average = 0.0;
  NSMutableData *text = [NSMutableData data];
  NSString *entries = @"stream=width,height,r_frame_rate,avg_frame_rate:"
    @"stream_side_data=rotation:format=start_time";
  /* A capital V leaves out the cover of a song. */
  if (!VEScanRun(@[ @"ffprobe", @"-v", @"quiet", @"-select_streams", @"V:0",
        @"-show_entries", entries, @"-of",
        @"default=noprint_wrappers=1", _path ], nil, _task,
        ^(const char *bytes, size_t length) {
          [text appendBytes: bytes length: length];
        }, nil))
    return NO;
  [text appendBytes: "" length: 1];
  char *rest = NULL;
  for (char *line = strtok_r([text mutableBytes], "\n", &rest); line != NULL;
       line = strtok_r(NULL, "\n", &rest))
    {
      double value = Field(line, "=");
      if (isnan(value))
        continue;
      if (strncmp(line, "width=", 6) == 0)
        width = value;
      else if (strncmp(line, "height=", 7) == 0)
        height = value;
      else if (strncmp(line, "rotation=", 9) == 0)
        rotation = value;
      else if (strncmp(line, "start_time=", 11) == 0)
        start = value;
      else if (strncmp(line, "r_frame_rate=", 13) == 0)
        nominal = value;
      else if (strncmp(line, "avg_frame_rate=", 15) == 0)
        average = value;
    }
  _start = start;
  /* FFmpeg counts the angle against the clock. */
  _rotation = ((-rotation % 360) + 360) % 360;
  double scale = MIN(1.0, kLongSide / (double)MAX(1, MAX(width, height)));
  _smallWidth = MAX(16, 2 * (int)lround(width * scale / 2.0));
  _smallHeight = MAX(16, 2 * (int)lround(height * scale / 2.0));
  BOOL turned = _rotation == 90 || _rotation == 270;
  _width = turned ? height : width;
  _height = turned ? width : height;
  /* A recording of varying rate names its finest step as the rate. */
  _framesPerSecond = average > 0.0 && nominal > average * 1.1
    ? average : nominal;
  return YES;
}

- (BOOL)readPacketsFrom:(double)from to:(double)to
{
  NSMutableArray *command = [NSMutableArray arrayWithObjects: @"ffprobe",
    @"-v", @"quiet", @"-select_streams", @"V:0", @"-show_entries",
    @"packet=pts_time,dts_time,size,flags", @"-of",
    @"compact=print_section=0", nil];
  if (from > 0.0 || to < HUGE_VAL)
    [command addObjectsFromArray: @[ @"-read_intervals",
      [NSString stringWithFormat: @"%.3f%%%@", _start + MAX(0.0, from),
        to < HUGE_VAL ? [NSString stringWithFormat: @"%.3f", _start + to]
                      : @""] ]];
  [command addObject: _path];

  __block NSUInteger room = 0;
  __block size_t used = 0;
  __block BOOL timeless = NO;
  char *line = calloc(1, 512);
  BOOL good = VEScanRun(command, nil, _task,
    ^(const char *bytes, size_t length) {
      for (size_t i = 0; i < length; i++)
        {
          if (bytes[i] != '\n')
            {
              if (used < 511)
                line[used++] = bytes[i];
              continue;
            }
          line[used] = '\0';
          used = 0;
          double time = Field(line, "pts_time="), size = Field(line, "size=");
          if (isnan(time))
            time = Field(line, "dts_time=");
          const char *flags = strstr(line, "flags=");
          if (isnan(size) || flags == NULL || size <= 0)
            continue;
          if (isnan(time))
            {
              timeless = YES;
              continue;
            }
          if (_count == room)
            {
              room = room * 2 + 4096;
              _packets = realloc(_packets, room * sizeof *_packets);
            }
          _packets[_count++] = (VEScanPacket){ time - _start, size,
            strchr(flags, 'K') != NULL && strchr(flags, 'D') == NULL, NO };
        }
    }, nil);
  free(line);
  if (!good || timeless || _count == 0)
    return NO;

  /* In the order of the file a picture that is later than all before it
   * closes everything up to itself. */
  double latest = -HUGE_VAL;
  for (NSUInteger i = 0; i < _count; i++)
    if (_packets[i].time > latest)
      {
        latest = _packets[i].time;
        _packets[i].closed = YES;
      }
  qsort(_packets, _count, sizeof *_packets, ComparePackets);
  NSUInteger first = 0;
  while (first < _count && !_packets[first].key)
    first++;
  /* A range that begins between two keyframes starts with the first. */
  if (first == _count)
    return NO;
  _count -= first;
  memmove(_packets, _packets + first, _count * sizeof *_packets);
  while (_count > 1 && _packets[_count - 1].time > to)
    _count--;
  while (_count > 1 && !_packets[_count - 1].closed)
    _count--;
  return YES;
}

- (BOOL)readRanges:(const NSRange *)ranges count:(NSUInteger)count
         selection:(NSString *)selection
           picture:(void (^)(const VEScanPicture *picture))block
             error:(NSError **)error
{
  BOOL turned = _rotation == 90 || _rotation == 270;
  int width = turned ? _smallHeight : _smallWidth;
  int height = turned ? _smallWidth : _smallHeight;
  NSString *turn = _rotation == 90 ? @"transpose=clock,"
    : _rotation == 270 ? @"transpose=cclock,"
    : _rotation == 180 ? @"hflip,vflip," : @"";
  NSString *filter = [NSString stringWithFormat: @"select='%@',"
    @"scale=%d:%d:flags=area,format=yuv420p,%@"
    @"metadata=mode=add:key=t:value=1,"
    @"metadata=mode=print:file=pipe\\\\:2:direct=1", selection,
    _smallWidth, _smallHeight, turn];
  size_t size = (size_t)width * height * 3 / 2;
  unsigned char *pixels = malloc(size);
  double *times = malloc(1024 * sizeof(double));
  __block NSUInteger pictures = 0;
  BOOL good = YES;

  for (NSUInteger done = 0; good && done < count; )
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      double begin = _packets[ranges[done].location].time, end = begin;
      NSMutableString *keep = [NSMutableString string];
      int terms = 0;
      while (done < count && terms < kPieceRanges
             && (end == begin || _packets[ranges[done].location].time
                                   < begin + kPieceSeconds))
        {
          /* One millisecond around: containers round their times. */
          end = _packets[NSMaxRange(ranges[done]) - 1].time;
          [keep appendFormat: @"%@between(pts*tb,%.4f,%.4f)",
            [keep length] > 0 ? @"+" : @"",
            _start + _packets[ranges[done].location].time - 0.0012,
            _start + end + 0.0012];
          done++;
          terms++;
          if (end == begin)
            end = begin + 1e-6;
        }
      NSArray *feeder = @[ @"ffmpeg", @"-v", @"quiet", @"-nostdin",
        @"-copyts", @"-ss", [NSString stringWithFormat: @"%.3f",
                                      MAX(0.0, begin)],
        @"-t", [NSString stringWithFormat: @"%.3f", end - begin + 1.0],
        @"-i", _path, @"-map", @"0:V:0", @"-c", @"copy",
        @"-avoid_negative_ts", @"disabled", @"-bsf:v",
        [NSString stringWithFormat: @"noise=drop='not(%@)'", keep],
        @"-f", @"nut", @"-" ];
      NSArray *command = @[ @"ffmpeg", @"-v", @"quiet", @"-copyts",
        @"-threads", @"1", @"-skip_loop_filter", @"all", @"-f", @"nut",
        @"-i", @"-", @"-filter_threads", @"1", @"-vf", filter,
        @"-fps_mode", @"passthrough", @"-c:v", @"rawvideo", @"-f",
        @"rawvideo", @"-" ];
      __block size_t filled = 0;
      __block unsigned int came = 0, taken = 0;
      __block BOOL lost = NO;
      VEScanRun(command, feeder, _task,
        ^(const char *bytes, size_t length) {
          while (length > 0)
            {
              size_t part = MIN(length, size - filled);
              memcpy(pixels + filled, bytes, part);
              filled += part;
              bytes += part;
              length -= part;
              if (filled < size)
                continue;
              filled = 0;
              if (taken == came)
                {
                  lost = YES;
                  continue;
                }
              VEScanPicture picture = { times[taken++ % 1024] - _start, width,
                height, pixels, pixels + width * height,
                pixels + width * height * 5 / 4 };
              pictures++;
              block(&picture);
            }
        },
        ^(const char *line) {
          double time = Field(line, "pts_time:");
          if (!isnan(time))
            times[came++ % 1024] = time;
        });
      good = ![_task isCancelled] && !lost;
      [pool drain];
    }
  free(pixels);
  free(times);
  if (good && pictures == 0)
    good = NO;
  if (!good && error != NULL && ![_task isCancelled])
    *error = VEScanError(_path, _(@"%@ cannot be read."));
  return good;
}

@end
