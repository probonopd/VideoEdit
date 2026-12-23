/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProxyGenerator.h"

#import "NSTask+VELaunch.h"
#import "VEToolLocator.h"

#import <signal.h>
#import <unistd.h>

static NSError *VEProxyError(NSInteger code, NSString *text)
{
  return [NSError errorWithDomain: @"VEProxyGenerator" code: code
                         userInfo: @{ NSLocalizedDescriptionKey: text }];
}

@implementation VEProxyGenerator
{
  NSString *_source;
  NSString *_proxyPath;
  double _duration;
  double _framesPerSecond;
  NSTask *_task;
  BOOL _cancelled;
}

@synthesize started = _started;
@synthesize progress = _progress;

+ (BOOL)quickTimeHoldsAudioCodecs:(NSArray<NSString *> *)codecs
{
  for (NSString *codec in codecs)
    if (![codec hasPrefix: @"pcm_"]
        && ![@[ @"aac", @"mp3", @"ac3", @"eac3", @"alac" ]
              containsObject: codec])
      return NO;
  return YES;
}

+ (NSString *)colorSpaceForNamed:(NSString *)named
                           width:(int)width
                          height:(int)height
{
  if ([named length] > 0 && ![named isEqualToString: @"unknown"]
      && ![named isEqualToString: @"reserved"])
    return named;
  return (long) width * height > 750000 ? @"bt709" : @"smpte170m";
}

+ (NSArray<NSString *> *)argumentsForFile:(NSString *)source
                          framesPerSecond:(double)framesPerSecond
                              colorSpace:(NSString *)colorSpace
                                 matroska:(BOOL)matroska
                                   toPath:(NSString *)proxy
{
  int keyframes = (int) lrint(framesPerSecond);
  if (keyframes < 1 || keyframes > 120)
    keyframes = 25;
  return @[
    @"-nostdin", @"-loglevel", @"error", @"-y",
    @"-i", source,
    /* The pictures MLT shows and every sound there is. */
    @"-map", @"0:v:0", @"-map", @"0:a?",
    /* The shorter side becomes 540 lines, so an upright film is not a
     * narrow strip. The scaler keeps the shape of the picture. */
    /* The note on the colours is only written, the colours stay: asking
     * the encoder for them would have them converted from what ffmpeg
     * takes a film without a note for. */
    @"-vf", [NSString stringWithFormat:
      @"scale=w='if(gt(iw,ih),-2,540)':h='if(gt(iw,ih),540,-2)',"
      @"setparams=colorspace=%@", colorSpace],
    @"-pix_fmt", @"yuv420p",
    @"-c:v", @"libx264", @"-preset", @"ultrafast", @"-crf", @"26",
    /* A keyframe every second: with the encoder's own 250 pictures every
     * step of scrubbing decodes five seconds on average to show one. */
    @"-g", [NSString stringWithFormat: @"%d", keyframes],
    /* Every picture at its own time, counted as the file counts it and
     * not rounded to the frame rate. */
    @"-fps_mode", @"passthrough", @"-enc_time_base", @"-1",
    @"-c:a", @"copy", @"-sn", @"-dn",
    @"-progress", @"pipe:1", @"-nostats",
    @"-f", matroska ? @"matroska" : @"mov",
    proxy ];
}

- (instancetype)initWithFile:(NSString *)source
             durationSeconds:(double)duration
             framesPerSecond:(double)framesPerSecond
                   proxyPath:(NSString *)proxyPath
{
  self = [super init];
  if (self != nil)
    {
      _source = [source copy];
      _proxyPath = [proxyPath copy];
      _duration = duration;
      _framesPerSecond = framesPerSecond;
    }
  return self;
}

- (void)dealloc
{
  [_source release];
  [_proxyPath release];
  [_started release];
  [_progress release];
  [_task release];
  [super dealloc];
}

- (BOOL)isCancelled
{
  @synchronized (self)
    {
      return _cancelled;
    }
}

- (void)cancel
{
  @synchronized (self)
    {
      _cancelled = YES;
      if (_task != nil && [_task isRunning])
        {
          [_task terminate];
          /* One that is held only learns of its end when it goes on. */
          [_task resume];
        }
    }
}

/* What ffprobe says about the pictures of a file, or nil. */
- (NSString *)entries:(NSString *)entries ofFile:(NSString *)path
{
  return [self entries: entries ofStreams: @"v:0" file: path];
}

- (NSString *)entries:(NSString *)entries ofStreams:(NSString *)streams
                 file:(NSString *)path
{
  NSTask *task = [[NSTask new] autorelease];
  task.launchPath = [VEToolLocator pathOfExecutable: @"ffprobe"];
  task.arguments = @[ @"-v", @"error", @"-select_streams", streams,
                      @"-show_entries", entries,
                      @"-of", @"csv=p=0", path ];
  NSPipe *pipe = [NSPipe pipe];
  task.standardOutput = pipe;
  task.standardError = [NSFileHandle fileHandleWithNullDevice];
  [task launchRegistered];
  NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitForExit];
  NSString *text = [[[NSString alloc] initWithData: data
    encoding: NSUTF8StringEncoding] autorelease];
  text = [text stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([task terminationStatus] != 0)
    return nil;
  return text;
}

- (BOOL)make:(NSError **)error
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *ffmpeg = [VEToolLocator pathOfExecutable: @"ffmpeg"];
  if (ffmpeg == nil || [VEToolLocator pathOfExecutable: @"ffprobe"] == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"ffmpeg is not installed"];
  NSString *part = [NSString stringWithFormat: @"%@.%d.part",
                             _proxyPath, (int) getpid()];
  NSString *log = [part stringByAppendingString: @".log"];
  [files removeItemAtPath: part error: NULL];
  [files createFileAtPath: log contents: [NSData data] attributes: nil];

  /* "1280,720,bt709" */
  NSArray *shape = [[self entries: @"stream=width,height,color_space"
                           ofFile: _source]
    componentsSeparatedByString: @","];
  if ([shape count] < 3)
    {
      [files removeItemAtPath: log error: NULL];
      if (error)
        *error = VEProxyError(2, [NSString stringWithFormat:
          @"%@ has no pictures that can be read.", _source]);
      return NO;
    }
  NSString *colors = [VEProxyGenerator
    colorSpaceForNamed: [shape[2] stringByTrimmingCharactersInSet:
                          [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                 width: [shape[0] intValue]
                height: [shape[1] intValue]];
  /* One codec in a line for every sound there is. */
  NSString *sounds = [self entries: @"stream=codec_name" ofStreams: @"a"
                              file: _source];
  NSMutableArray *codecs = [NSMutableArray array];
  for (NSString *line in [sounds ?: @"" componentsSeparatedByString: @"\n"])
    if ([line length] > 0)
      [codecs addObject: line];
  BOOL quickTime = [VEProxyGenerator quickTimeHoldsAudioCodecs: codecs];
  NSArray *arguments = [VEProxyGenerator argumentsForFile: _source
                                          framesPerSecond: _framesPerSecond
                                               colorSpace: colors
                                                 matroska: !quickTime
                                                   toPath: part];
  NSTask *task = [[NSTask new] autorelease];
  /* The user's work comes first on every processor. */
  NSString *nice = [VEToolLocator pathOfExecutable: @"nice"];
  if (nice != nil)
    {
      task.launchPath = nice;
      task.arguments = [@[ @"-n", @"19", ffmpeg ]
        arrayByAddingObjectsFromArray: arguments];
    }
  else
    {
      task.launchPath = ffmpeg;
      task.arguments = arguments;
    }
  NSPipe *output = [NSPipe pipe];
  task.standardOutput = output;
  task.standardError = [NSFileHandle fileHandleForWritingAtPath: log];

  BOOL launched = NO;
  @synchronized (self)
    {
      if (!_cancelled)
        {
          [task launchRegistered];
          ASSIGN(_task, task);
          launched = YES;
        }
    }
  if (launched)
    {
      if (_started != nil)
        _started(task);
      /* "out_time_us=1234567" once in half a second. */
      NSFileHandle *reading = [output fileHandleForReading];
      NSMutableData *line = [NSMutableData data];
      NSData *chunk;
      while ([(chunk = [reading availableData]) length] > 0)
        {
          [line appendData: chunk];
          NSString *text = [[[NSString alloc] initWithData: line
            encoding: NSASCIIStringEncoding] autorelease];
          NSRange found = [text rangeOfString: @"out_time_us="
                                      options: NSBackwardsSearch];
          NSRange end = found.location == NSNotFound
            ? found
            : [text rangeOfString: @"\n" options: 0
                            range: NSMakeRange(found.location,
                                    [text length] - found.location)];
          if (end.location == NSNotFound)
            continue;
          double seconds =
            [[text substringFromIndex: NSMaxRange(found)] doubleValue] / 1e6;
          [line setLength: 0];
          if (_progress != nil && _duration > 0.0)
            _progress(MAX(0.0, MIN(1.0, seconds / _duration)));
        }
      [task waitForExit];
      if (_started != nil)
        _started(nil);
      @synchronized (self)
        {
          DESTROY(_task);
        }
    }

  NSError *failure = nil;
  if (!launched || [self isCancelled])
    failure = VEProxyError(3, @"The proxy was cancelled.");
  else if ([task terminationStatus] != 0)
    {
      NSString *said = [NSString stringWithContentsOfFile: log
        encoding: NSUTF8StringEncoding error: NULL];
      failure = VEProxyError(4, [NSString stringWithFormat:
        @"ffmpeg could not make the proxy of %@ (%d): %@", _source,
        [task terminationStatus], said ?: @""]);
    }
  else
    {
      /* An exit code of 0 is no film: it has to be as long as the
       * original. */
      NSString *length = [self entries: @"format=duration" ofFile: part];
      double made = [length length] > 0 ? [length doubleValue] : -1.0;
      if (made < 0.0 || (_duration > 0.0
                         && fabs(made - _duration) > MAX(0.5,
                                                         _duration * 0.01)))
        failure = VEProxyError(5, [NSString stringWithFormat:
          @"The proxy of %@ is %.2f s long, the film %.2f s.", _source,
          made, _duration]);
    }
  [files removeItemAtPath: log error: NULL];
  if (failure == nil
      && rename([part fileSystemRepresentation],
                [_proxyPath fileSystemRepresentation]) != 0)
    failure = VEProxyError(6, [NSString stringWithFormat:
      @"The proxy could not be moved to %@.", _proxyPath]);
  if (failure != nil)
    {
      [files removeItemAtPath: part error: NULL];
      if (error)
        *error = failure;
      return NO;
    }
  return YES;
}

@end
