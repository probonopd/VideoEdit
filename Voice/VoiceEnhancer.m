/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VoiceEnhancer.h"
#import "VoiceLauncher.h"

#import <errno.h>
#import <stdio.h>
#import <string.h>
#import <sys/resource.h>

NSString * const VoiceEnhancerErrorDomain = @"VoiceEnhancerErrorDomain";
NSString * const VoiceEnhancerDetailKey = @"VoiceEnhancerDetail";

/* How much of the whole time has gone after the first and the second pass. */
static const double kAfterReading = 0.05;
static const double kAfterProcessing = 0.95;

/* How much of what ffmpeg says is kept: the measurement stands at the end,
 * and what went wrong as well. */
static const NSUInteger kKeptCharacters = 32768;

@interface VoiceEnhancer ()
@property (atomic, readwrite) double progress;
@end

@implementation VoiceEnhancer
{
  NSString *_ffmpegPath;
  NSString *_modelPath;
  NSString *_inputPath;
  NSString *_outputPath;
  VoiceEnhanceSettings *_settings;

  /* Guards the two below, since cancelling comes from another thread. */
  NSLock *_lock;
  NSTask *_task;
  BOOL _cancelled;
  BOOL _started;
}

+ (NSString *)unfinishedFileMark
{
  return @".unfinished-";
}

- (instancetype)initWithFFmpegPath:(NSString *)ffmpegPath
                         modelPath:(NSString *)modelPath
                         inputPath:(NSString *)inputPath
                        outputPath:(NSString *)outputPath
                          settings:(VoiceEnhanceSettings *)settings
{
  self = [super init];
  if (self != nil)
    {
      _ffmpegPath = [ffmpegPath copy];
      _modelPath = [modelPath copy];
      _inputPath = [inputPath copy];
      _outputPath = [outputPath copy];
      _settings = [settings copy];
      _lock = [NSLock new];
    }
  return self;
}

- (void)dealloc
{
  [_ffmpegPath release];
  [_modelPath release];
  [_inputPath release];
  [_outputPath release];
  [_settings release];
  [_lock release];
  [_task release];
  [_progressHandler release];
  [_completionHandler release];
  [super dealloc];
}

#pragma mark - Errors

- (NSError *)errorWithCode:(VoiceEnhancerError)code detail:(NSString *)detail
{
  NSString *text = nil;
  switch (code)
    {
    case VoiceEnhancerErrorCancelled:
      text = @"The voice was not processed because it was cancelled.";
      break;
    case VoiceEnhancerErrorNoFFmpeg:
      text = @"The program ffmpeg, which processes the voice, was not found or does not start.";
      break;
    case VoiceEnhancerErrorMissingFilter:
      text = @"The installed ffmpeg lacks a filter that is needed to process the voice. Install a complete FFmpeg.";
      break;
    case VoiceEnhancerErrorNoModel:
      text = @"The file that the noise reduction works with is missing or damaged.";
      break;
    case VoiceEnhancerErrorUnreadableInput:
      text = @"The recording cannot be read.";
      break;
    case VoiceEnhancerErrorNoSound:
      text = @"There is no sound in this file.";
      break;
    case VoiceEnhancerErrorDiskFull:
      text = @"There is not enough room on the disk for the processed voice.";
      break;
    case VoiceEnhancerErrorCannotWrite:
      text = @"The processed voice cannot be written to the disk.";
      break;
    case VoiceEnhancerErrorFailed:
      text = @"The voice could not be processed.";
      break;
    }
  NSMutableDictionary *info =
    [NSMutableDictionary dictionaryWithObject: text
                                       forKey: NSLocalizedDescriptionKey];
  if ([detail length] > 0)
    info[VoiceEnhancerDetailKey] = detail;
  return [NSError errorWithDomain: VoiceEnhancerErrorDomain code: code
                         userInfo: info];
}

/* What went wrong according to what ffmpeg says. */
- (NSError *)errorFromText:(NSString *)text
{
  static const struct
  {
    const char *words;
    VoiceEnhancerError code;
  } known[] = {
    { "No space left on device", VoiceEnhancerErrorDiskFull },
    { "No such filter", VoiceEnhancerErrorMissingFilter },
    { "Error applying option", VoiceEnhancerErrorMissingFilter },
    { "matches no streams", VoiceEnhancerErrorNoSound },
    { "Error opening input", VoiceEnhancerErrorUnreadableInput },
    { "Error opening output", VoiceEnhancerErrorCannotWrite }
  };
  for (NSUInteger i = 0; i < sizeof(known) / sizeof(known[0]); i++)
    if ([text rangeOfString: @(known[i].words)].location != NSNotFound)
      return [self errorWithCode: known[i].code detail: text];
  return [self errorWithCode: VoiceEnhancerErrorFailed detail: text];
}

#pragma mark - Running ffmpeg

/* "00:01:02.50" behind the name, in seconds, or -1. */
+ (double)timeBehind:(NSString *)name inLine:(NSString *)line
{
  NSRange found = [line rangeOfString: name];
  if (found.location == NSNotFound)
    return -1.0;
  NSArray<NSString *> *parts =
    [[line substringFromIndex: NSMaxRange(found)]
      componentsSeparatedByString: @":"];
  if ([parts count] < 3)
    return -1.0;
  return [parts[0] doubleValue] * 3600.0 + [parts[1] doubleValue] * 60.0
    + [parts[2] doubleValue];
}

- (void)reportProgress:(double)progress
{
  self.progress = progress;
  if (_progressHandler != nil)
    [self performSelectorOnMainThread: @selector(deliverProgress)
                           withObject: nil
                        waitUntilDone: NO
                                modes: [self deliveryModes]];
}

/* All that ffmpeg says until it ends, or nil with an error. */
- (NSString *)outputOfArguments:(NSArray<NSString *> *)arguments
                           from:(double)from
                             to:(double)to
                          error:(NSError **)error
{
  NSTask *task = [[NSTask new] autorelease];
  NSPipe *pipe = [NSPipe pipe];
  /* GNUstep enters a process into its list after it has started. The run
   * loop of another thread can collect one that ends at once before that,
   * and this one would wait for it without end. So a shell waits for a line
   * and then becomes ffmpeg; the line is written when the list is right. */
  NSPipe *gate = [NSPipe pipe];
  [task setLaunchPath: @"/bin/sh"];
  [task setArguments:
    [@[ @"-c", @"IFS= read -r go && exec \"$0\" \"$@\"", _ffmpegPath ]
      arrayByAddingObjectsFromArray: arguments]];
  [task setStandardInput: gate];
  [task setStandardOutput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError: pipe];

  [_lock lock];
  BOOL cancelled = _cancelled;
  NSString *problem = nil;
  if (!cancelled)
    {
      NS_DURING
        if (![[NSFileManager defaultManager]
               isExecutableFileAtPath: _ffmpegPath])
          [NSException raise: NSInvalidArgumentException
                      format: @"There is no program %@", _ffmpegPath];
        [VoiceLauncher launch: task];
        _task = [task retain];
        [[gate fileHandleForWriting] writeData:
          [@"\n" dataUsingEncoding: NSASCIIStringEncoding]];
        [[gate fileHandleForWriting] closeFile];
      NS_HANDLER
        problem = [localException reason] ?: [localException name];
      NS_ENDHANDLER
    }
  [_lock unlock];
  if (cancelled || problem != nil)
    {
      *error = [self errorWithCode: cancelled ? VoiceEnhancerErrorCancelled
                                              : VoiceEnhancerErrorNoFFmpeg
                            detail: problem];
      return nil;
    }
  /* Somebody may be playing a film meanwhile. */
  setpriority(PRIO_PROCESS, [task processIdentifier], 10);

  NSMutableString *text = [NSMutableString string];
  NSMutableData *unread = [NSMutableData data];
  NSFileHandle *handle = [pipe fileHandleForReading];
  double duration = 0.0;
  for (;;)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      NSData *data = [handle availableData];
      [unread appendData: data];
      BOOL ended = [data length] == 0;
      const char *bytes = [unread bytes];
      NSUInteger end = [unread length];
      while (!ended && end > 0 && bytes[end - 1] != '\n')
        end--;
      NSData *whole = [unread subdataWithRange: NSMakeRange(0, end)];
      NSString *lines =
        [[[NSString alloc] initWithData: whole encoding: NSUTF8StringEncoding]
          autorelease];
      if (lines == nil)
        lines = [[[NSString alloc] initWithData: whole
                    encoding: NSISOLatin1StringEncoding] autorelease];
      [unread replaceBytesInRange: NSMakeRange(0, end) withBytes: NULL
                           length: 0];

      double reached = -1.0;
      for (NSString *line in [lines componentsSeparatedByString: @"\n"])
        {
          double time = [VoiceEnhancer timeBehind: @"out_time=" inLine: line];
          if (time >= 0.0)
            reached = time;
          time = [VoiceEnhancer timeBehind: @"Duration: " inLine: line];
          if (time > 0.0 && duration == 0.0)
            duration = time;
        }
      if (reached >= 0.0 && duration > 0.0)
        [self reportProgress: from + (to - from) * MIN(1.0, reached / duration)];

      [text appendString: lines];
      if ([text length] > kKeptCharacters)
        [text deleteCharactersInRange:
                NSMakeRange(0, [text length] - kKeptCharacters)];
      [pool release];
      if (ended)
        break;
    }
  [task waitUntilExit];

  [_lock lock];
  [_task release];
  _task = nil;
  cancelled = _cancelled;
  [_lock unlock];
  if (cancelled)
    {
      *error = [self errorWithCode: VoiceEnhancerErrorCancelled detail: nil];
      return nil;
    }
  if ([task terminationStatus] != 0)
    {
      *error = [self errorFromText: text];
      return nil;
    }
  return text;
}

#pragma mark - The passes

- (NSString *)unfinishedPath:(NSString *)name
{
  return [_outputPath stringByAppendingFormat: @"%@%d-%p-%@",
                      [VoiceEnhancer unfinishedFileMark],
                      [[NSProcessInfo processInfo] processIdentifier],
                      self, name];
}

- (NSError *)errorAfterPassesThrough:(NSString *)readPath
                                 and:(NSString *)processedPath
                                  to:(NSString *)finishedPath
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSError *error = nil;
  NSString *text =
    [self outputOfArguments:
            [VoiceEnhanceChain argumentsToRead: _inputPath
                                   streamIndex: _streamIndex
                                    outputPath: readPath]
                       from: 0.0 to: kAfterReading error: &error];
  if (text == nil)
    return error;
  if (![VoiceEnhanceChain readSamplesInto: &_measurement fromText: text]
      || _measurement.sampleCount == 0)
    return [self errorWithCode: VoiceEnhancerErrorNoSound detail: text];

  text = [self outputOfArguments:
                 [VoiceEnhanceChain argumentsToProcess: readPath
                                           measurement: _measurement
                                              settings: _settings
                                             modelPath: _modelPath
                                            outputPath: processedPath]
                            from: kAfterReading to: kAfterProcessing
                           error: &error];
  if (text == nil)
    return error;
  [files removeItemAtPath: readPath error: NULL];
  if (![VoiceEnhanceChain readLoudnessInto: &_measurement fromText: text])
    return [self errorWithCode: VoiceEnhancerErrorFailed detail: text];

  text = [self outputOfArguments:
                 [VoiceEnhanceChain argumentsToFinish: processedPath
                                          measurement: _measurement
                                             settings: _settings
                                         alwaysStereo: _alwaysStereo
                                           outputPath: finishedPath]
                            from: kAfterProcessing to: 1.0 error: &error];
  if (text == nil)
    return error;

  /* An encoder that ran out of something can still end well. */
  unsigned long long size =
    [[files attributesOfItemAtPath: finishedPath error: NULL] fileSize];
  if (size < (unsigned long long)_measurement.sampleCount * 2)
    return [self errorWithCode: VoiceEnhancerErrorFailed detail: text];

  /* In one step, also over an older file of this name. */
  if (rename([finishedPath fileSystemRepresentation],
             [_outputPath fileSystemRepresentation]) != 0)
    return [self errorWithCode: VoiceEnhancerErrorCannotWrite
                        detail: @(strerror(errno))];
  return nil;
}

/* ffmpeg would only say that some filter could not be made. */
- (BOOL)modelIsReadable
{
  static const char mark[] = "rnnoise-nu model file";
  NSData *begin = [[NSFileHandle fileHandleForReadingAtPath: _modelPath ?: @""]
                    readDataOfLength: sizeof(mark) - 1];
  return [begin length] == sizeof(mark) - 1
    && memcmp([begin bytes], mark, sizeof(mark) - 1) == 0;
}

- (BOOL)run:(NSError **)error
{
  NSError *problem = nil;
  NSFileManager *files = [NSFileManager defaultManager];
  if (![files isExecutableFileAtPath: _ffmpegPath ?: @""])
    problem = [self errorWithCode: VoiceEnhancerErrorNoFFmpeg detail: nil];
  else if (![files isReadableFileAtPath: _inputPath ?: @""])
    problem = [self errorWithCode: VoiceEnhancerErrorUnreadableInput
                           detail: _inputPath];
  else if ([_settings isStageOn: VoiceEnhanceStageNoiseReduction]
           && ![self modelIsReadable])
    problem = [self errorWithCode: VoiceEnhancerErrorNoModel
                           detail: _modelPath];
  if (problem == nil)
    {
      NSArray<NSString *> *paths = @[ [self unfinishedPath: @"read"],
                                      [self unfinishedPath: @"processed"],
                                      [self unfinishedPath: @"finished"] ];
      problem = [self errorAfterPassesThrough: paths[0] and: paths[1]
                                           to: paths[2]];
      for (NSString *path in paths)
        [files removeItemAtPath: path error: NULL];
    }
  if (problem == nil)
    self.progress = 1.0;
  else if (error != NULL)
    *error = problem;
  return problem == nil;
}

#pragma mark - On a thread

/* Also while a dialog or a menu is open. */
- (NSArray<NSString *> *)deliveryModes
{
  return @[ NSDefaultRunLoopMode, @"NSModalPanelRunLoopMode",
            @"NSEventTrackingRunLoopMode" ];
}

- (void)start
{
  if (_started)
    [NSException raise: NSInternalInconsistencyException
                format: @"A voice enhancer works once"];
  _started = YES;
  [NSThread detachNewThreadSelector: @selector(runOnThread) toTarget: self
                         withObject: nil];
}

- (void)runOnThread
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSError *error = nil;
  [self run: &error];
  [self performSelectorOnMainThread: @selector(deliverEnd:) withObject: error
                      waitUntilDone: NO modes: [self deliveryModes]];
  [pool release];
}

- (void)deliverProgress
{
  if (_progressHandler != nil)
    _progressHandler(self.progress);
}

- (void)deliverEnd:(NSError *)error
{
  if (error == nil)
    [self deliverProgress];
  void (^handler)(NSError *) = [_completionHandler retain];
  /* The handlers often hold on to who holds on to this. */
  self.completionHandler = nil;
  self.progressHandler = nil;
  if (handler != nil)
    handler(error);
  [handler release];
}

- (void)cancel
{
  [_lock lock];
  _cancelled = YES;
  if (_task != nil)
    [_task terminate];
  [_lock unlock];
}

@end
