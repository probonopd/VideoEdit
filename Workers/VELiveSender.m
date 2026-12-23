/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEBuildOptions.h"
#if VE_UPLOAD

#import "VELiveSender.h"
#import "VELiveSettings.h"
#import "VELiveFeed.h"
#import "VECaptureProcess.h"
#import "VEUploadErrors.h"
#import "VEUploadStore.h"

#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <unistd.h>

static NSString * const kKeyFile = @"live-stream.ffpreset";
static NSString * const kLogFile = @"live-stream.log";
/* A connection that takes nothing for this long is taken for dead. */
static NSString * const kPatience = @"10000000";
static const double kNothingLeft = 6.0;
/* Between two tries; the service must not be hammered. */
static const double kFirstWait = 2.0;
static const double kLongestWait = 15.0;

@implementation VELiveSender
{
  VELiveFeed *_feed;
  VELiveQuality *_quality;
  VELiveTarget *_target;
  VEUploadStore *_store;
  NSString *_certificatesFile;
  VECaptureProcess *_process;
  VELiveSenderState _state;
  NSString *_problem;
  BOOL _wanted;
  double _lastLook;
  double _launchedAt;
  double _nextTry;
  double _wait;
  unsigned long long _sizeNow;
  unsigned long long _sizeBefore;
  double _sizeChanged;
  double _secondsSending;
  double _secondsInterrupted;
  int _interruptions;
  int _dropped;
  int _droppedBefore;
  double _speed;
  double _sendingSince;
}

@synthesize certificatesFile = _certificatesFile;
@synthesize state = _state;
@synthesize problem = _problem;
@synthesize secondsSending = _secondsSending;
@synthesize secondsInterrupted = _secondsInterrupted;
@synthesize interruptions = _interruptions;
@synthesize speed = _speed;

static double Now(void)
{
  return [NSDate timeIntervalSinceReferenceDate];
}

- (instancetype)initWithFeed:(VELiveFeed *)feed
                     quality:(VELiveQuality *)quality
                      target:(VELiveTarget *)target
                       store:(VEUploadStore *)store
{
  self = [super init];
  if (self != nil)
    {
      _feed = [feed retain];
      _quality = [quality retain];
      _target = [target retain];
      _store = [store retain];
      _wait = kFirstWait;
    }
  return self;
}

- (void)dealloc
{
  [self stop];
  [_feed release];
  [_quality release];
  [_target release];
  [_store release];
  [_certificatesFile release];
  [_problem release];
  [super dealloc];
}

#pragma mark - What FFmpeg is asked for

+ (NSArray<NSString *> *)argumentsForFeed:(VELiveFeed *)feed
                                  quality:(VELiveQuality *)quality
                                   server:(NSString *)server
                                  keyFile:(NSString *)keyFile
                         certificatesFile:(NSString *)certificates
{
  NSString *rate = [NSString stringWithFormat: @"%d",
                             quality.framesPerSecond];
  NSString *distance = [NSString stringWithFormat: @"%d",
                                 quality.framesPerSecond * 2];
  NSString *bits = [NSString stringWithFormat: @"%dk", quality.bitrate];
  NSMutableArray *arguments = [NSMutableArray arrayWithObjects:
    @"-hide_banner", @"-loglevel", @"warning", @"-nostats",
    @"-progress", @"pipe:1", @"-stats_period", @"0.5",
    @"-thread_queue_size", @"1024", @"-f", @"mpegts",
    @"-i", feed.picturePath, nil];
  if (feed.soundPath != nil)
    [arguments addObjectsFromArray: @[
      @"-thread_queue_size", @"1024", @"-f", @"mpegts",
      @"-i", feed.soundPath ]];
  else
    /* The service wants sound, be it silence. */
    [arguments addObjectsFromArray: @[
      @"-f", @"lavfi", @"-i", @"anullsrc=r=44100:cl=stereo" ]];
  [arguments addObjectsFromArray: @[
    @"-map", @"0:v", @"-map", @"1:a",
    /* On the grid of the stream's frames: a gap, as between the parts of
     * a recording, is filled with the picture before it. Then into the
     * frame of the stream, with black beside a picture of another shape. */
    @"-filter:v", [NSString stringWithFormat:
      @"fps=%@,scale=%d:%d:force_original_aspect_ratio=decrease"
      @":flags=bicubic:in_color_matrix=bt709:out_color_matrix=bt709,"
      @"pad=%d:%d:-1:-1,format=yuv420p",
      rate, quality.width, quality.height, quality.width, quality.height],
    @"-c:v", @"libx264", @"-preset", @"veryfast", @"-profile:v", @"high",
    /* Constant bitrate (CBR), a keyframe every two seconds wherever the
     * picture changes, two B-frames. */
    @"-b:v", bits, @"-minrate", bits, @"-maxrate", bits, @"-bufsize", bits,
    @"-x264-params", @"nal-hrd=cbr:force-cfr=1",
    @"-g", distance, @"-keyint_min", distance, @"-sc_threshold", @"0",
    @"-bf", @"2", @"-refs", @"1",
    @"-color_primaries", @"bt709", @"-color_trc", @"bt709",
    @"-colorspace", @"bt709", @"-color_range", @"tv",
    /* A gap in the sound becomes silence, so that it stays with the
     * picture. */
    @"-filter:a", @"aresample=async=1000",
    @"-c:a", @"aac", @"-b:a", @"128k", @"-ar", @"44100", @"-ac", @"2",
    @"-rw_timeout", kPatience ]];
  if ([server hasPrefix: @"rtmps://"])
    {
      /* The certificate of the server is checked, and its name. */
      [arguments addObjectsFromArray: @[ @"-tls_verify", @"1" ]];
      if (certificates != nil)
        [arguments addObjectsFromArray: @[ @"-ca_file", certificates ]];
    }
  /* The key: FFmpeg reads "rtmp_playpath=<key>" from this file. */
  [arguments addObjectsFromArray: @[ @"-fpre", keyFile, @"-f", @"flv",
                                     server ]];
  return arguments;
}

- (BOOL)writeKeyFile:(NSError **)error
{
  if (![_store prepare: error])
    return NO;
  NSString *path = [_store pathOfFileNamed: kKeyFile];
  unlink([path fileSystemRepresentation]);
  int descriptor = open([path fileSystemRepresentation],
                        O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
  NSData *text = [[NSString stringWithFormat: @"rtmp_playpath=%@\n",
                            _target.key]
                   dataUsingEncoding: NSUTF8StringEncoding];
  BOOL written = descriptor >= 0
    && write(descriptor, [text bytes], [text length])
         == (ssize_t)[text length];
  if (descriptor >= 0)
    close(descriptor);
  if (!written && error)
    *error = VEUploadMakeError(VEUploadErrorStorage,
      [NSString stringWithFormat: @"%@: %s", path, strerror(errno)]);
  return written;
}

#pragma mark - Running

- (BOOL)launch
{
  [_process release];
  _process = [VECaptureProcess new];
  _process.niceness = 10;
  _process.keepsValues = YES;
  [_feed emptyForNewReader];
  _sizeNow = _sizeBefore = 0;
  _droppedBefore += _dropped;
  _dropped = 0;
  _launchedAt = _sizeChanged = Now();
  NSArray *arguments = [VELiveSender
    argumentsForFeed: _feed quality: _quality server: _target.server
             keyFile: [_store pathOfFileNamed: kKeyFile]
    certificatesFile: _certificatesFile];
  return [_process launch: arguments
                      log: [_store pathOfFileNamed: kLogFile]];
}

- (BOOL)start:(NSError **)error
{
  NSString *problem = [VELiveTarget problemWithServer: _target.server]
    ?: [VELiveTarget problemWithKey: _target.key];
  if (problem != nil)
    {
      if (error)
        *error = VEUploadMakeError(VEUploadErrorMetadataRefused, problem);
      return NO;
    }
  if (![self writeKeyFile: error])
    return NO;
  _wanted = YES;
  _lastLook = Now();
  if (![self launch])
    {
      _wanted = NO;
      if (error)
        *error = VEUploadMakeError(VEUploadErrorUnexpectedAnswer,
          UL(@"ffmpeg was not found. VideoEdit needs FFmpeg to stream."));
      return NO;
    }
  _state = VELiveSenderConnecting;
  return YES;
}

- (void)setProblem:(NSString *)problem
{
  if (problem == _problem)
    return;
  [_problem release];
  _problem = [problem copy];
}

+ (NSString *)explanationOfLog:(NSString *)log isCertificate:(BOOL *)fatal
{
  NSString *lower = [log lowercaseString];
  BOOL (^says)(NSString *) = ^BOOL(NSString *words)
    {
      return [lower rangeOfString: words].location != NSNotFound;
    };
  *fatal = NO;
  if (says(@"certificate") || says(@"unable to verify"))
    {
      *fatal = YES;
      return UL(@"The server did not prove who it is: its certificate is "
                @"not valid for this address. Nothing was sent to it. "
                @"Check the server address and the date of this computer.");
    }
  if (says(@"failed to resolve") || says(@"name or service not known")
      || says(@"temporary failure in name resolution"))
    return UL(@"The server was not found. Check the Internet connection "
              @"and the server address.");
  if (says(@"connection refused"))
    return UL(@"The server refused the connection.");
  if (says(@"network is unreachable") || says(@"no route to host"))
    return UL(@"There is no connection to the Internet.");
  if (says(@"timed out"))
    return UL(@"The server took nothing any more, so the connection was "
              @"given up and is made again.");
  return UL(@"The server ended the connection. A wrong Stream Key, a "
              @"stream that is not enabled or a connection that broke "
              @"look like this.");
}

- (NSString *)reasonFromLog
{
  NSString *log = [NSString stringWithContentsOfFile:
    [_store pathOfFileNamed: kLogFile] encoding: NSUTF8StringEncoding
                                            error: NULL];
  if ([log length] > 4000)
    log = [log substringFromIndex: [log length] - 4000];
  BOOL fatal = NO;
  NSString *text = [VELiveSender explanationOfLog: log ?: @""
                                    isCertificate: &fatal];
  if (fatal)
    _state = VELiveSenderGaveUp;
  return text;
}

- (BOOL)hasGivenUp
{
  return _state == VELiveSenderGaveUp;
}

- (void)look
{
  if (!_wanted || _state == VELiveSenderGaveUp)
    return;
  double now = Now();
  double passed = MAX(0.0, MIN(now - _lastLook, 5.0));
  _lastLook = now;
  if (_state == VELiveSenderSending)
    _secondsSending += passed;
  else if (_state == VELiveSenderInterrupted)
    _secondsInterrupted += passed;

  if (_process != nil && [_process hasEnded])
    {
      /* It ended by itself: the connection was refused, cut or stood
       * still. */
      if (_state != VELiveSenderInterrupted)
        _interruptions++;
      _state = VELiveSenderInterrupted;
      [self setProblem: [self reasonFromLog]];
      /* The shell around it still waits for its keyboard. */
      [_process askToEnd];
      [_process release];
      _process = nil;
      _nextTry = now + _wait;
      _wait = MIN(_wait * 2.0, kLongestWait);
      return;
    }
  if (_process == nil)
    {
      if (now >= _nextTry && _state == VELiveSenderInterrupted
          && ![self launch])
        _nextTry = now + _wait;
      return;
    }
  unsigned long long size = (unsigned long long)
    [[_process valueNamed: @"total_size"] longLongValue];
  _dropped = [[_process valueNamed: @"drop_frames"] intValue];
  NSString *speed = [_process valueNamed: @"speed"];
  if ([speed hasSuffix: @"x"])
    _speed = [speed doubleValue];
  if (size != _sizeNow)
    {
      _sizeBefore += size > _sizeNow ? size - _sizeNow : 0;
      _sizeNow = size;
      _sizeChanged = now;
      if (_state != VELiveSenderSending)
        {
          _state = VELiveSenderSending;
          _sendingSince = now;
          [self setProblem: nil];
        }
      /* It has held for a while: the next break is a new one. */
      if (now - _launchedAt > 30.0)
        _wait = kFirstWait;
    }
  else if (_state == VELiveSenderSending && now - _sizeChanged > kNothingLeft)
    {
      _interruptions++;
      _state = VELiveSenderInterrupted;
      [self setProblem: UL(@"The server takes nothing at the moment.")];
    }
}

- (double)sendingFor
{
  return _state == VELiveSenderSending ? Now() - _sendingSince : 0.0;
}

- (unsigned long long)bytesSent
{
  return _sizeBefore;
}

- (int)droppedFrames
{
  return _droppedBefore + _dropped;
}

- (void)stop
{
  if (!_wanted)
    return;
  _wanted = NO;
  if (_process != nil)
    {
      /* It gets the end of the feed and of its keyboard, sends what it has
       * and closes the stream as the service expects. */
      [_process waitForEnd];
      [_process release];
      _process = nil;
    }
  [_store removeFileNamed: kKeyFile];
  if (_state != VELiveSenderGaveUp)
    _state = VELiveSenderIdle;
}

@end

#endif
