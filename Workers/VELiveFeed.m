/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VELiveFeed.h"
#import "VECaptureProcess.h"
#import "VECaptureSession.h"
#import "VEToolLocator.h"
#import "NSTask+VELaunch.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

/* What FFmpeg keeps for a reader that is slow before it drops: some seconds
 * of picture. */
static NSString * const kQueue = @"600";
/* The sound between the two programs, well above what is sent in the end. */
static NSString * const kHopSound = @"256k";

static NSString * const kStillFilter =
  @"scale=trunc(iw/2)*2:trunc(ih/2)*2:out_color_matrix=bt709"
  @":out_range=tv,format=yuv420p";

static NSError *FeedError(NSString *message)
{
  return [NSError errorWithDomain: VECaptureErrorDomain code: 3
                         userInfo: @{ NSLocalizedDescriptionKey: message }];
}

static NSString *Seconds(double value)
{
  char text[64];
  snprintf(text, sizeof(text), "%.6f", value);
  char *comma = strchr(text, ',');
  if (comma != NULL)
    *comma = '.';
  return [NSString stringWithUTF8String: text];
}

@implementation VELiveFeed
{
  NSString *_folder;
  BOOL _hasSound;
  double _epoch;
  /* Picture and sound: what FFmpeg writes into, what the reader reads. */
  int _in[2];
  int _out[2];
  NSLock *_lock;
  BOOL _open;
  BOOL _stop;
  BOOL _empty;
  NSUInteger _room;
  BOOL _threadEnded;
  unsigned long long _passed;
  unsigned long long _dropped;
  VECaptureProcess *_still;
}

@synthesize hasSound = _hasSound;
@synthesize room = _room;

- (instancetype)initWithFolder:(NSString *)folder hasSound:(BOOL)hasSound
{
  self = [super init];
  if (self != nil)
    {
      _folder = [folder copy];
      _hasSound = hasSound;
      _lock = [NSLock new];
      _in[0] = _in[1] = _out[0] = _out[1] = -1;
      _epoch = [[NSDate date] timeIntervalSince1970];
      _room = kKept;
    }
  return self;
}

- (void)dealloc
{
  [self close];
  [_folder release];
  [_lock release];
  [super dealloc];
}

- (NSString *)pathOfPipe:(NSString *)name
{
  return [_folder stringByAppendingPathComponent: name];
}

- (NSArray<NSString *> *)inputPaths
{
  return _hasSound
    ? @[ [self pathOfPipe: @"picture.in"], [self pathOfPipe: @"sound.in"] ]
    : @[ [self pathOfPipe: @"picture.in"] ];
}

- (NSString *)picturePath
{
  return [self pathOfPipe: @"picture.out"];
}

- (NSString *)soundPath
{
  return _hasSound ? [self pathOfPipe: @"sound.out"] : nil;
}

- (double)time
{
  return [[NSDate date] timeIntervalSince1970] - _epoch;
}

- (BOOL)isOpen
{
  return _open;
}

#pragma mark - The pipes

/* Open for reading and writing: opening never waits for the other side,
 * and the other side never sees an end as long as this is open. */
- (int)openPipe:(NSString *)name error:(NSError **)error
{
  const char *path = [[self pathOfPipe: name] fileSystemRepresentation];
  unlink(path);
  if (mkfifo(path, 0600) != 0)
    {
      if (error)
        *error = FeedError([NSString stringWithFormat:
          @"mkfifo %s: %s", path, strerror(errno)]);
      return -1;
    }
  int descriptor = open(path, O_RDWR | O_NONBLOCK | O_CLOEXEC);
  if (descriptor < 0 && error)
    *error = FeedError([NSString stringWithFormat:
      @"open %s: %s", path, strerror(errno)]);
  return descriptor;
}

- (BOOL)open:(NSError **)error
{
  if (_open)
    return YES;
  NSFileManager *fm = [NSFileManager defaultManager];
  if (![fm createDirectoryAtPath: _folder withIntermediateDirectories: YES
                      attributes: @{ NSFilePosixPermissions: @0700 }
                           error: error])
    return NO;
  /* Also when it was there already. */
  if (chmod([_folder fileSystemRepresentation], 0700) != 0)
    {
      if (error)
        *error = FeedError([NSString stringWithFormat:
          @"chmod %@: %s", _folder, strerror(errno)]);
      return NO;
    }
  int count = _hasSound ? 2 : 1;
  NSArray *names = @[ @"picture", @"sound" ];
  for (int i = 0; i < count; i++)
    {
      _in[i] = [self openPipe: [names[i] stringByAppendingString: @".in"]
                        error: error];
      _out[i] = [self openPipe: [names[i] stringByAppendingString: @".out"]
                         error: error];
      if (_in[i] < 0 || _out[i] < 0)
        {
          [self closePipes];
          return NO;
        }
#ifdef F_SETPIPE_SZ
      /* Room for a moment in which the reader is busy; a pipe of the
       * usual size holds less than one key frame. */
      fcntl(_out[i], F_SETPIPE_SZ, 1024 * 1024);
      fcntl(_in[i], F_SETPIPE_SZ, 1024 * 1024);
#endif
    }
  _stop = NO;
  _threadEnded = NO;
  _open = YES;
  [NSThread detachNewThreadSelector: @selector(handOn) toTarget: self
                         withObject: nil];
  return YES;
}

- (void)closePipes
{
  for (int i = 0; i < 2; i++)
    {
      if (_in[i] >= 0)
        close(_in[i]);
      if (_out[i] >= 0)
        close(_out[i]);
      _in[i] = _out[i] = -1;
    }
  for (NSString *name in @[ @"picture.in", @"picture.out", @"sound.in",
                            @"sound.out" ])
    unlink([[self pathOfPipe: name] fileSystemRepresentation]);
}

- (void)close
{
  [self endStill];
  if (!_open)
    return;
  [_lock lock];
  _stop = YES;
  [_lock unlock];
  for (;;)
    {
      [_lock lock];
      BOOL ended = _threadEnded;
      [_lock unlock];
      if (ended)
        break;
      usleep(5000);
    }
  [self closePipes];
  _open = NO;
}

/* What is kept for a reader that is busy for a moment, in bytes; beyond it
 * the reader is too slow or gone, and what comes is dropped. */
static const NSUInteger kKept = 24 * 1024 * 1024;

/* The thread. Nothing in it waits for the reader. */
- (void)handOn
{
  char bytes[65536];
  int count = _hasSound ? 2 : 1;
  NSMutableData *kept[2] = { [NSMutableData data], [NSMutableData data] };
  for (;;)
    {
      [_lock lock];
      BOOL stop = _stop;
      BOOL empty = _empty;
      _empty = NO;
      [_lock unlock];
      if (stop)
        break;
      if (empty)
        for (int i = 0; i < count; i++)
          {
            [kept[i] setLength: 0];
            while (read(_out[i], bytes, sizeof(bytes)) > 0)
              ;
          }
      struct pollfd waiting[4];
      for (int i = 0; i < count; i++)
        {
          waiting[i].fd = _in[i];
          waiting[i].events = POLLIN;
          waiting[i].revents = 0;
          /* A descriptor below 0 is not looked at. */
          waiting[count + i].fd = [kept[i] length] > 0 ? _out[i] : -1;
          waiting[count + i].events = POLLOUT;
          waiting[count + i].revents = 0;
        }
      if (poll(waiting, count * 2, 100) <= 0)
        continue;
      unsigned long long passed = 0, dropped = 0;
      for (int i = 0; i < count; i++)
        {
          if (waiting[i].revents & POLLIN)
            {
              ssize_t got = read(_in[i], bytes, sizeof(bytes));
              if (got > 0 && [kept[i] length] + got <= _room)
                [kept[i] appendBytes: bytes length: got];
              else if (got > 0)
                dropped += got;
            }
          if ([kept[i] length] == 0)
            continue;
          ssize_t put = write(_out[i], [kept[i] bytes], [kept[i] length]);
          if (put > 0)
            {
              [kept[i] replaceBytesInRange: NSMakeRange(0, put)
                                 withBytes: NULL length: 0];
              passed += put;
            }
        }
      [_lock lock];
      _passed += passed;
      _dropped += dropped;
      [_lock unlock];
    }
  [_lock lock];
  _threadEnded = YES;
  [_lock unlock];
}

- (void)emptyForNewReader
{
  [_lock lock];
  _empty = YES;
  [_lock unlock];
}

- (unsigned long long)bytesPassed
{
  [_lock lock];
  unsigned long long count = _passed;
  [_lock unlock];
  return count;
}

- (unsigned long long)bytesDropped
{
  [_lock lock];
  unsigned long long count = _dropped;
  [_lock unlock];
  return count;
}

#pragma mark - What FFmpeg is asked for

+ (NSString *)teeEscaped:(NSString *)path
{
  NSMutableString *escaped = [NSMutableString string];
  for (NSUInteger i = 0; i < [path length]; i++)
    {
      unichar c = [path characterAtIndex: i];
      if (c == '\\' || c == '\'' || c == '|' || c == '[' || c == ']'
          || c == ' ' || c == '\t')
        [escaped appendString: @"\\"];
      [escaped appendFormat: @"%C", c];
    }
  return escaped;
}

/* FFmpeg's muxer that writes in a thread of its own and drops what it
 * cannot write, rather than making the recording wait. */
- (NSArray<NSString *> *)droppingOptionsWithOffset:(double)offset
{
  return @[ @"fifo_format", @"mpegts", @"drop_pkts_on_overflow", @"1",
            @"attempt_recovery", @"1", @"recover_any_error", @"1",
            @"recovery_wait_time", @"1", @"queue_size", kQueue,
            @"format_opts",
            [@"output_ts_offset=" stringByAppendingString: Seconds(offset)] ];
}

/* The same muxers for everything that is sent into the pipes, so that the
 * times of the film and of the still picture mean the same. */
- (NSString *)teeOutputIntoPipe:(NSString *)name offset:(double)offset
{
  NSMutableString *output = [NSMutableString stringWithString: @"[f=fifo"];
  NSArray *dropping = [self droppingOptionsWithOffset: offset];
  for (NSUInteger i = 0; i + 1 < [dropping count]; i += 2)
    [output appendFormat: @":%@=%@", dropping[i], dropping[i + 1]];
  /* Whatever happens to it, the file goes on. */
  [output appendFormat: @":onfail=ignore]%@",
          [VELiveFeed teeEscaped: [self pathOfPipe: name]]];
  return output;
}

- (NSArray<NSString *> *)pictureOutputForFile:(NSString *)file
                                    container:(NSArray<NSString *> *)options
                                   startingAt:(double)epoch
{
  NSMutableString *first = [NSMutableString stringWithString: @"[f=matroska"];
  for (NSUInteger i = 0; i + 1 < [options count]; i += 2)
    [first appendFormat: @":%@=%@",
           [options[i] substringFromIndex: 1], options[i + 1]];
  [first appendFormat: @"]%@", [VELiveFeed teeEscaped: file]];

  NSString *second = [self teeOutputIntoPipe: @"picture.in"
                                      offset: epoch - _epoch];
  /* Both take the same packets, and Matroska wants the header of the
   * codec apart from them. */
  return @[ @"-flags", @"+global_header", @"-f", @"tee",
            [NSString stringWithFormat: @"%@|%@", first, second] ];
}

- (NSArray<NSString *> *)soundOutputForInputs:(NSArray<NSNumber *> *)inputs
                                       filter:(NSString *)filter
                                   startingAt:(double)epoch
{
  if (!_hasSound || [inputs count] == 0)
    return @[];
  NSMutableArray *arguments = [NSMutableArray array];
  if ([inputs count] == 1)
    [arguments addObjectsFromArray: @[
      @"-map", [NSString stringWithFormat: @"%d:a", [inputs[0] intValue]],
      @"-filter:a", filter ]];
  else
    [arguments addObjectsFromArray: @[
      @"-filter_complex", [NSString stringWithFormat:
        @"[%d:a]%@[feed1];[%d:a]%@[feed2];"
        @"[feed1][feed2]amix=inputs=2:normalize=0[feed]",
        [inputs[0] intValue], filter, [inputs[1] intValue], filter],
      @"-map", @"[feed]" ]];
  [arguments addObjectsFromArray: @[
    @"-c:a", @"aac", @"-b:a", kHopSound, @"-f", @"tee",
    [self teeOutputIntoPipe: @"sound.in" offset: epoch - _epoch] ]];
  return arguments;
}

#pragma mark - The still picture

- (BOOL)showsStill
{
  @synchronized (self)
    {
      return _still != nil && ![_still hasEnded];
    }
}

/* The last picture of a film as a file; nil when there is none. */
- (NSString *)lastPictureOfFile:(NSString *)film
{
  NSString *ffmpeg = [VEToolLocator pathOfExecutable: @"ffmpeg"];
  NSString *picture = [self pathOfPipe: @"still.bmp"];
  [[NSFileManager defaultManager] removeItemAtPath: picture error: NULL];
  if (ffmpeg == nil || film == nil)
    return nil;
  NSTask *task = [[NSTask new] autorelease];
  [task setLaunchPath: ffmpeg];
  /* Every picture of the last second takes the place of the one before. */
  [task setArguments: @[ @"-hide_banner", @"-loglevel", @"error", @"-y",
                         @"-sseof", @"-1", @"-i", film, @"-update", @"1",
                         picture ]];
  [task setStandardInput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardOutput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  [task launchRegistered];
  [task waitUntilExit];
  return [[NSFileManager defaultManager] fileExistsAtPath: picture]
    ? picture : nil;
}

- (BOOL)showStillOfFile:(NSString *)film
                   size:(NSSize)size
                   rate:(int)framesPerSecond
{
  @synchronized (self)
    {
      if (!_open)
        return NO;
      [self endStill];
      NSString *rate = [NSString stringWithFormat: @"%d",
                                 framesPerSecond > 0 ? framesPerSecond : 30];
      NSString *distance = [NSString stringWithFormat: @"%d",
                                     [rate intValue] * 2];
      NSString *picture = [self lastPictureOfFile: film];
      /* Never ahead of the clock (FFmpeg would begin with half a second
       * at once): the times of the film that follows must not lie before
       * those of the still. */
      NSMutableArray *arguments = [NSMutableArray arrayWithObjects:
        @"-hide_banner", @"-loglevel", @"error", @"-nostats", @"-y", nil];
      if (picture != nil)
        [arguments addObjectsFromArray: @[
          @"-readrate", @"1", @"-readrate_initial_burst", @"0",
          @"-loop", @"1", @"-framerate", rate, @"-i", picture ]];
      else
        {
          if (size.width < 2 || size.height < 2)
            size = NSMakeSize(1280, 720);
          [arguments addObjectsFromArray: @[
            @"-readrate", @"1", @"-readrate_initial_burst", @"0",
          @"-f", @"lavfi", @"-i", [NSString stringWithFormat:
              @"color=c=black:s=%dx%d:r=%@", (int)size.width / 2 * 2,
              (int)size.height / 2 * 2, rate] ]];
        }
      if (_hasSound)
        [arguments addObjectsFromArray: @[
          @"-readrate", @"1", @"-readrate_initial_burst", @"0",
          @"-f", @"lavfi", @"-i", @"anullsrc=r=48000:cl=stereo" ]];
      double offset = [self time];
      [arguments addObjectsFromArray: @[
        @"-map", @"0:v", @"-vf", kStillFilter,
        @"-c:v", @"libx264", @"-preset", @"ultrafast", @"-g", distance,
        @"-color_primaries", @"bt709", @"-color_trc", @"bt709",
        @"-colorspace", @"bt709", @"-color_range", @"tv",
        @"-f", @"tee",
        [self teeOutputIntoPipe: @"picture.in" offset: offset] ]];
      if (_hasSound)
        [arguments addObjectsFromArray: @[
          @"-map", @"1:a", @"-c:a", @"aac", @"-b:a", kHopSound,
          @"-f", @"tee",
          [self teeOutputIntoPipe: @"sound.in" offset: offset] ]];
      _still = [VECaptureProcess new];
      _still.orphanPipes = [self inputPaths];
      if (![_still launch: arguments log: nil])
        {
          [_still release];
          _still = nil;
          return NO;
        }
      return YES;
    }
}

- (void)endStill
{
  @synchronized (self)
    {
      if (_still == nil)
        return;
      /* Really gone before anything else is sent: two that send at once
       * would mix their times. It ends at once when asked. */
      [_still waitForEnd];
      [_still release];
      _still = nil;
    }
}

@end
