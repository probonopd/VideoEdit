/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECaptureSession.h"
#import "VEToolLocator.h"

NSString * const VECaptureErrorDomain = @"VECaptureErrorDomain";

@implementation VECaptureSource

@synthesize kind = _kind;
@synthesize device = _device;
@synthesize name = _name;

+ (instancetype)sourceWithKind:(VECaptureKind)kind
                        device:(NSString *)device
                          name:(NSString *)name
{
  VECaptureSource *source = [[[self alloc] init] autorelease];
  source->_kind = kind;
  source->_device = [device copy];
  source->_name = [name copy];
  return source;
}

- (void)dealloc
{
  [_device release];
  [_name release];
  [super dealloc];
}

@end

@implementation VECaptureSession
{
  VECaptureSource *_source;
  NSString *_audioInput;
  NSString *_output;
  NSString *_logPath;
  NSTask *_task;
  NSPipe *_input;
}

static NSError *CaptureError(NSString *message)
{
  return [NSError errorWithDomain: VECaptureErrorDomain
                             code: 1
                         userInfo: @{ NSLocalizedDescriptionKey: message }];
}

/* The input devices ffmpeg was built with, from "ffmpeg -devices". */
+ (NSSet<NSString *> *)ffmpegInputDevices
{
  static NSSet *devices = nil;
  if (devices != nil)
    return devices;
  NSMutableSet *found = [NSMutableSet set];
  NSString *ffmpeg = [VEToolLocator pathOfExecutable: @"ffmpeg"];
  if (ffmpeg != nil)
    {
      NSTask *task = [[NSTask new] autorelease];
      [task setLaunchPath: ffmpeg];
      [task setArguments: @[ @"-hide_banner", @"-devices" ]];
      NSPipe *pipe = [NSPipe pipe];
      [task setStandardOutput: pipe];
      [task setStandardError: [NSFileHandle fileHandleWithNullDevice]];
      [task launch];
      NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
      [task waitUntilExit];
      NSString *text = [[[NSString alloc] initWithData: data
                                              encoding: NSUTF8StringEncoding]
                         autorelease];
      for (NSString *line in [text componentsSeparatedByString: @"\n"])
        {
          /* " D  x11grab  X11 screen capture": D in the first column
           * means ffmpeg can read from it; "a,b" lists aliases. */
          NSMutableArray *words = [NSMutableArray array];
          for (NSString *word in [line componentsSeparatedByCharactersInSet:
                                   [NSCharacterSet whitespaceCharacterSet]])
            if ([word length] > 0)
              [words addObject: word];
          if ([line length] < 4 || [line characterAtIndex: 1] != 'D'
              || [words count] < 2)
            continue;
          for (NSString *name in [words[1] componentsSeparatedByString: @","])
            [found addObject: name];
        }
    }
  devices = [found copy];
  return devices;
}

+ (NSArray<VECaptureSource *> *)availableSources
{
  NSMutableArray *sources = [NSMutableArray array];
  NSSet *devices = [self ffmpegInputDevices];
  NSString *display = [[[NSProcessInfo processInfo] environment]
                         objectForKey: @"DISPLAY"];
  if ([display length] > 0 && [devices containsObject: @"x11grab"])
    [sources addObject: [VECaptureSource sourceWithKind: VECaptureKindScreen
                                                 device: display
                                                   name: _(@"Entire Screen")]];
  if ([devices containsObject: @"v4l2"])
    {
      NSFileManager *fm = [NSFileManager defaultManager];
      NSArray *entries = [[fm contentsOfDirectoryAtPath: @"/dev" error: NULL]
        sortedArrayUsingSelector: @selector(localizedStandardCompare:)];
      for (NSString *entry in entries)
        {
          if (![entry hasPrefix: @"video"])
            continue;
          /* Linux names the camera behind a device; reading the name
           * does not open the camera. */
          NSString *label = [NSString stringWithContentsOfFile:
            [NSString stringWithFormat: @"/sys/class/video4linux/%@/name",
                      entry]
                                                      encoding: NSUTF8StringEncoding
                                                         error: NULL];
          label = [label stringByTrimmingCharactersInSet:
                           [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          NSString *device = [@"/dev" stringByAppendingPathComponent: entry];
          NSString *name = [label length] > 0
            ? [NSString stringWithFormat: @"%@ (%@)", label, device]
            : [NSString stringWithFormat: _(@"Camera (%@)"), device];
          [sources addObject: [VECaptureSource
                                sourceWithKind: VECaptureKindCamera
                                        device: device
                                          name: name]];
        }
    }
  /* No device of its own: whichever sound system the Sound row chooses
   * is what it records. Offered only when there is one, or "Audio Only"
   * would be a choice with nothing behind it. */
  if ([[self availableAudioInputs] count] > 0)
    [sources addObject: [VECaptureSource sourceWithKind: VECaptureKindAudio
                                                 device: @""
                                                   name: _(@"Audio Only")]];
  return sources;
}

+ (NSArray<NSString *> *)availableAudioInputs
{
  NSSet *devices = [self ffmpegInputDevices];
  NSMutableArray *inputs = [NSMutableArray array];
  for (NSString *system in @[ @"pulse", @"alsa", @"sndio", @"oss" ])
    if ([devices containsObject: system])
      [inputs addObject: system];
  return inputs;
}

+ (NSString *)audioDeviceForInput:(NSString *)input
{
  return [input isEqualToString: @"oss"] ? @"/dev/dsp" : @"default";
}

+ (NSArray<NSString *> *)argumentsForSource:(VECaptureSource *)source
                                 audioInput:(NSString *)audioInput
                                     output:(NSString *)output
{
  /* No -nostdin: ffmpeg reads "q" on its input to finish the file. */
  NSMutableArray *arguments =
    [NSMutableArray arrayWithObjects: @"-hide_banner",
                    @"-loglevel", @"error", @"-y", nil];
  if (source.kind == VECaptureKindAudio)
    {
      /* The only input there is, so nothing to -map: a single audio
       * stream needs no picking apart from a second, video one. */
      [arguments addObjectsFromArray: @[ @"-f", audioInput,
                                         @"-i", [self audioDeviceForInput: audioInput],
                                         @"-c:a", @"aac", output ]];
      return arguments;
    }
  if (source.kind == VECaptureKindScreen)
    [arguments addObjectsFromArray: @[ @"-f", @"x11grab",
                                       @"-framerate", @"30",
                                       @"-i", source.device ]];
  else
    [arguments addObjectsFromArray: @[ @"-f", @"v4l2",
                                       @"-i", source.device ]];
  if (audioInput != nil)
    [arguments addObjectsFromArray: @[ @"-f", audioInput,
                                       @"-i", [self audioDeviceForInput: audioInput],
                                       @"-map", @"0:v", @"-map", @"1:a",
                                       @"-c:a", @"aac" ]];
  [arguments addObjectsFromArray: @[ @"-c:v", @"libx264",
                                     @"-preset", @"ultrafast",
                                     @"-crf", @"20",
                                     @"-pix_fmt", @"yuv420p",
                                     output ]];
  return arguments;
}

- (instancetype)initWithSource:(VECaptureSource *)source
                    audioInput:(NSString *)audioInput
                        output:(NSString *)output
{
  self = [super init];
  if (self != nil)
    {
      _source = [source retain];
      _audioInput = [audioInput copy];
      _output = [output copy];
    }
  return self;
}

- (void)dealloc
{
  if ([self isRecording])
    [self stop: NULL];
  [_source release];
  [_audioInput release];
  [_output release];
  [_logPath release];
  [_task release];
  [_input release];
  [super dealloc];
}

- (NSString *)output
{
  return _output;
}

- (BOOL)isRecording
{
  return _task != nil && [_task isRunning];
}

- (NSString *)failureReason
{
  NSString *log = [NSString stringWithContentsOfFile: _logPath
                                            encoding: NSUTF8StringEncoding
                                               error: NULL];
  NSArray *lines = [[log stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                     componentsSeparatedByString: @"\n"];
  return [lines lastObject] ?: @"";
}

- (BOOL)start:(NSError **)error
{
  NSString *ffmpeg = [VEToolLocator pathOfExecutable: @"ffmpeg"];
  if (ffmpeg == nil)
    {
      if (error)
        *error = CaptureError(_(@"ffmpeg was not found. VideoEdit needs "
                                @"FFmpeg to record."));
      return NO;
    }
  if (_source.kind == VECaptureKindCamera
      && ![[NSFileManager defaultManager] fileExistsAtPath: _source.device])
    {
      if (error)
        *error = CaptureError([NSString stringWithFormat:
                   _(@"The camera %@ is not there."), _source.device]);
      return NO;
    }
  if (_source.kind == VECaptureKindAudio && _audioInput == nil)
    {
      if (error)
        *error = CaptureError(_(@"Audio Only needs a sound system chosen "
                                @"to record from."));
      return NO;
    }

  [_logPath release];
  _logPath = [[_output stringByAppendingPathExtension: @"log"] retain];
  [[NSFileManager defaultManager] createFileAtPath: _logPath
                                          contents: nil
                                        attributes: nil];
  [_task release];
  _task = [NSTask new];
  [_input release];
  _input = [[NSPipe pipe] retain];
  [_task setLaunchPath: ffmpeg];
  [_task setArguments: [[self class] argumentsForSource: _source
                                             audioInput: _audioInput
                                                 output: _output]];
  [_task setStandardInput: _input];
  [_task setStandardOutput: [NSFileHandle fileHandleWithNullDevice]];
  [_task setStandardError:
    [NSFileHandle fileHandleForWritingAtPath: _logPath]];
  [_task launch];

  /* A device that cannot be opened makes ffmpeg give up at once; say so
   * now rather than when the user stops a recording that never ran. */
  [NSThread sleepForTimeInterval: 0.5];
  if (![_task isRunning])
    {
      if (error)
        *error = CaptureError([NSString stringWithFormat:
                   _(@"Recording could not start: %@"),
                   [self failureReason]]);
      [[NSFileManager defaultManager] removeItemAtPath: _logPath error: NULL];
      return NO;
    }
  return YES;
}

- (BOOL)stop:(NSError **)error
{
  if (![self isRecording])
    {
      if (error)
        *error = CaptureError(_(@"Nothing is being recorded."));
      return NO;
    }
  [[_input fileHandleForWriting] writeData:
    [@"q" dataUsingEncoding: NSASCIIStringEncoding]];
  [[_input fileHandleForWriting] closeFile];
  [_task waitUntilExit];

  NSDictionary *attributes = [[NSFileManager defaultManager]
    attributesOfItemAtPath: _output error: NULL];
  BOOL written = [_task terminationStatus] == 0
                 && [attributes fileSize] > 0;
  if (!written && error)
    *error = CaptureError([NSString stringWithFormat:
               _(@"The recording could not be finished: %@"),
               [self failureReason]]);
  [[NSFileManager defaultManager] removeItemAtPath: _logPath error: NULL];
  return written;
}

@end
