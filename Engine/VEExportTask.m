/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEExportTask.h"

#import <ctype.h>
#import <errno.h>
#import <sys/select.h>
#import <sys/wait.h>
#import <unistd.h>

NSString * const VEExportWidthKey = @"width";
NSString * const VEExportHeightKey = @"height";
NSString * const VEExportFPSKey = @"fps";
NSString * const VEExportVideoCodecKey = @"vcodec";
NSString * const VEExportAudioCodecKey = @"acodec";
NSString * const VEExportVideoBitrateKey = @"vb";
NSString * const VEExportAudioBitrateKey = @"ab";
NSString * const VEExportFormatKey = @"format";
NSString * const VEExportGpuTypeKey = @"gpuAccelerationType";
NSString * const VEExportCodecKey = @"codec";
NSString * const VEExportGOPKey = @"gop";
NSString * const VEExportWatermarkEnabledKey = @"watermarkEnabled";
NSString * const VEExportWatermarkTextKey = @"watermarkText";
NSString * const VEExportWatermarkImagePathKey = @"watermarkImagePath";
NSString * const VEExportWatermarkPositionKey = @"watermarkPosition";
NSString * const VEExportWatermarkOpacityKey = @"watermarkOpacity";
NSString * const VEExportAudioOnlyKey = @"audioOnly";
NSString * const VEExportIncludeChaptersKey = @"includeChapters";

typedef NS_ENUM(NSInteger, VEAutodetectedGpuType)
{
  VEAutodetectedGpuTypeNone = 0,
  VEAutodetectedGpuTypeVAAPI,
  VEAutodetectedGpuTypeNVENC
};

/* melt prints progress as carriage-return-separated status lines on its
 * stderr; "percentage: N" is the only stable field across MLT versions.
 * The number carries no trailing percent sign. Returns the percentage
 * text of a line, or nil when none is present. */
static NSString *VEPercentageInLine(NSString *line)
{
  NSRange marker =
    [line rangeOfString: @"percentage:"
                options: NSCaseInsensitiveSearch];
  if (marker.location == NSNotFound)
    return nil;
  NSUInteger i = NSMaxRange(marker);
  while (i < line.length
         && !isdigit((unsigned char) [line characterAtIndex: i]))
    {
      if ([line characterAtIndex: i] == '%')
        return nil;
      i++;
    }
  NSUInteger start = i;
  while (i < line.length
         && isdigit((unsigned char) [line characterAtIndex: i]))
    i++;
  if (i == start)
    return nil;
  return [line substringWithRange: NSMakeRange(start, i - start)];
}

@implementation VEExportTask
{
  NSString *_xmlString;
  NSURL *_outputURL;
  NSDictionary *_settings;

  /* Everything below is guarded by _stateLock; the reader and supervisor
   * threads touch overlapping fields, so one coarse lock beats cleverness
   * here - contention is negligible at these rates. */
  NSLock *_stateLock;
  NSTask *_task;
  BOOL _started;
  BOOL _cancelled;
  BOOL _finished;
  double _progress;
  NSDate *_startedAt;

  int _pipeFDs[2];
  NSMutableString *_partialLines[2];
  NSMutableString *_stderrTail;

  NSString *_tempXMLPath;
}

- (instancetype)initWithXMLString:(NSString *)xmlString
                        outputURL:(NSURL *)outputURL
                         settings:(NSDictionary *)settings
{
  self = [super init];
  if (!self)
    return nil;
  if (!xmlString.length || !outputURL)
    {
      [self release];
      return nil;
    }
  _xmlString = [xmlString copy];
  _outputURL = [outputURL copy];
  /* Copied defensively: the caller may mutate its dictionary while the
   * export runs in the background. */
  _settings = settings ? [settings copy] : @{};
  _stateLock = [NSLock new];
  _pipeFDs[0] = -1;
  _pipeFDs[1] = -1;
  return self;
}

- (void)dealloc
{
  [_stateLock lock];
  NSTask *task = _task;
  NSString *tempPath = [_tempXMLPath copy];
  [_stateLock unlock];

  /* A task deallocated mid-run would orphan a running process; tearing it
   * down here keeps the system consistent even against misuse. */
  if (task && task.isRunning)
    [task terminate];
  [task release];
  if (tempPath)
    {
      [[NSFileManager defaultManager] removeItemAtPath: tempPath
                                                 error: nil];
      [tempPath release];
    }
  [_partialLines[0] release];
  [_partialLines[1] release];
  [_stderrTail release];
  [_startedAt release];
  [_tempXMLPath release];
  [_stateLock release];
  [super dealloc];
}

#pragma mark - State

- (BOOL)isRunning
{
  [_stateLock lock];
  BOOL running = _started && !_finished;
  [_stateLock unlock];
  return running;
}

- (double)progress
{
  [_stateLock lock];
  double value = _progress;
  [_stateLock unlock];
  return value;
}

/* Locates an executable along PATH like a shell would; nil when absent so
 * callers fail visibly instead of guessing an install location. */
+ (NSString *)pathOfExecutable:(NSString *)name
{
  const char *pathEnv = getenv("PATH");
  NSString *searchPath = pathEnv && *pathEnv
    ? @(pathEnv)
    : @"/usr/local/bin:/usr/bin:/bin";
  for (NSString *dir in [searchPath componentsSeparatedByString: @":"])
    {
      if (!dir.length)
        continue;
      NSString *candidate =
        [dir stringByAppendingPathComponent: name];
      if ([[NSFileManager defaultManager]
                 isExecutableFileAtPath: candidate])
        return candidate;
    }
  return nil;
}

+ (BOOL)vaapiAvailable
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *renderDevs = [fm contentsOfDirectoryAtPath: @"/dev/dri" error: nil];
  for (NSString *entry in renderDevs)
    {
      if ([entry hasPrefix: @"renderD"])
        return YES;
    }
  return NO;
}

+ (BOOL)nvencAvailable
{
  return [self pathOfExecutable: @"nvidia-smi"] != nil;
}

+ (VEAutodetectedGpuType)autodetectedGpuType
{
  if ([self nvencAvailable])
    return VEAutodetectedGpuTypeNVENC;
  if ([self vaapiAvailable])
    return VEAutodetectedGpuTypeVAAPI;
  return VEAutodetectedGpuTypeNone;
}

- (VEExportGpuType)effectiveGpuType
{
  NSNumber *gpuTypeNum = _settings[VEExportGpuTypeKey];
  VEExportGpuType gpuType = gpuTypeNum ? [gpuTypeNum integerValue] : VEExportGpuTypeAuto;

  if (gpuType == VEExportGpuTypeAuto)
    {
      VEAutodetectedGpuType detected = [VEExportTask autodetectedGpuType];
      switch (detected)
        {
          case VEAutodetectedGpuTypeNVENC: return VEExportGpuTypeNVENC;
          case VEAutodetectedGpuTypeVAAPI: return VEExportGpuTypeVAAPI;
          default: return VEExportGpuTypeNone;
        }
    }
  return gpuType;
}

- (NSString *)xmlStringWithWatermark
{
  NSNumber *enabledNum = _settings[VEExportWatermarkEnabledKey];
  if (!enabledNum || ![enabledNum boolValue])
    return _xmlString;

  NSString *watermarkText = _settings[VEExportWatermarkTextKey];
  NSString *watermarkImagePath = _settings[VEExportWatermarkImagePathKey];
  NSNumber *positionNum = _settings[VEExportWatermarkPositionKey];
  NSNumber *opacityNum = _settings[VEExportWatermarkOpacityKey];
  double opacity = opacityNum ? [opacityNum doubleValue] : 0.5;

  VEExportWatermarkPosition position = positionNum ? [positionNum integerValue] : VEExportWatermarkPositionBottomRight;

  NSString *filterXML = nil;

  if (watermarkText.length > 0)
    {
      NSString *geometry = [self geometryStringForPosition:position size:0.15];
      filterXML = [NSString stringWithFormat:
        @"  <filter mlt_service=\"text\">\n"
        @"    <property name=\"string\">%@</property>\n"
        @"    <property name=\"weight\">200</property>\n"
        @"    <property name=\"colour\">white</property>\n"
        @"    <property name=\"outlinecolour\">black</property>\n"
        @"    <property name=\"outline\">1</property>\n"
        @"    <property name=\"rect\">%@:%g</property>\n"
        @"  </filter>\n",
        [self escapeXMLString:watermarkText],
        geometry,
        opacity];
    }
  else if (watermarkImagePath.length > 0)
    {
      NSString *geometry = [self geometryStringForPosition:position size:0.2];
      filterXML = [NSString stringWithFormat:
        @"  <filter mlt_service=\"watermark\">\n"
        @"    <property name=\"input\">%@</property>\n"
        @"    <property name=\"rect\">%@:%g</property>\n"
        @"  </filter>\n",
        [self escapeXMLString:watermarkImagePath],
        geometry,
        opacity];
    }
  else
    {
      return _xmlString;
    }

  NSRange tractorRange = [_xmlString rangeOfString:@"<tractor"];
  if (tractorRange.location == NSNotFound)
    return _xmlString;

  NSUInteger insertPos = NSMaxRange(tractorRange);
  NSRange endTagRange = [_xmlString rangeOfString:@">" options:0 range:NSMakeRange(insertPos, [_xmlString length] - insertPos)];
  if (endTagRange.location == NSNotFound)
    return _xmlString;

  insertPos = NSMaxRange(endTagRange);

  return [_xmlString stringByReplacingCharactersInRange:NSMakeRange(insertPos, 0)
                                            withString:filterXML];
}

- (NSString *)xmlStringWithChapters:(NSString *)baseXML
{
  NSNumber *includeChapters = _settings[VEExportIncludeChaptersKey];
  if (!includeChapters || ![includeChapters boolValue])
    return baseXML;

  NSArray *markers = _settings[@"markers"];
  if (!markers || markers.count == 0)
    return baseXML;

  NSMutableString *chapterProps = [NSMutableString string];
  for (NSDictionary *marker in markers)
    {
      NSNumber *timeNum = marker[@"time"];
      NSString *label = marker[@"label"] ?: @"Chapter";
      if (!timeNum)
        continue;
      double time = [timeNum doubleValue];
      NSInteger hours = (NSInteger)(time / 3600);
      NSInteger minutes = ((NSInteger)time % 3600) / 60;
      double seconds = fmod(time, 60);
      NSString *chapterStr = [NSString stringWithFormat:@"chapter:%02ld:%02ld:%06.3f=%@",
                             (long)hours, (long)minutes, seconds, label];
      [chapterProps appendFormat:@"<property name=\"%@\">%@</property>\n",
       [self escapeXMLString:chapterStr],
       [self escapeXMLString:label]];
    }

  if (chapterProps.length == 0)
    return baseXML;

  NSRange tractorRange = [baseXML rangeOfString:@"<tractor"];
  if (tractorRange.location == NSNotFound)
    return baseXML;

  NSUInteger insertPos = NSMaxRange(tractorRange);
  NSRange endTagRange = [baseXML rangeOfString:@">" options:0 range:NSMakeRange(insertPos, [baseXML length] - insertPos)];
  if (endTagRange.location == NSNotFound)
    return baseXML;

  insertPos = NSMaxRange(endTagRange);

  return [baseXML stringByReplacingCharactersInRange:NSMakeRange(insertPos, 0)
                                            withString:chapterProps];
}

- (NSString *)geometryStringForPosition:(VEExportWatermarkPosition)position size:(double)size
{
  double width = size;
  double height = size;
  double x = 0.0;
  double y = 0.0;

  switch (position)
    {
      case VEExportWatermarkPositionTopLeft:
        x = 0.0;
        y = 0.0;
        break;
      case VEExportWatermarkPositionTopRight:
        x = 1.0 - width;
        y = 0.0;
        break;
      case VEExportWatermarkPositionBottomLeft:
        x = 0.0;
        y = 1.0 - height;
        break;
      case VEExportWatermarkPositionBottomRight:
        x = 1.0 - width;
        y = 1.0 - height;
        break;
      case VEExportWatermarkPositionCenter:
        x = (1.0 - width) / 2.0;
        y = (1.0 - height) / 2.0;
        break;
    }

  return [NSString stringWithFormat:@"%g%%,%g%%:%g%%,%g%%",
          x * 100, y * 100, width * 100, height * 100];
}

- (NSString *)escapeXMLString:(NSString *)input
{
  if (!input)
    return @"";
  NSMutableString *escaped = [input mutableCopy];
  [escaped replaceOccurrencesOfString:@"&" withString:@"&amp;" options:0 range:NSMakeRange(0, escaped.length)];
  [escaped replaceOccurrencesOfString:@"<" withString:@"&lt;" options:0 range:NSMakeRange(0, escaped.length)];
  [escaped replaceOccurrencesOfString:@">" withString:@"&gt;" options:0 range:NSMakeRange(0, escaped.length)];
  [escaped replaceOccurrencesOfString:@"\"" withString:@"&quot;" options:0 range:NSMakeRange(0, escaped.length)];
  [escaped replaceOccurrencesOfString:@"'" withString:@"&apos;" options:0 range:NSMakeRange(0, escaped.length)];
  return [escaped autorelease];
}

/* Consumer options after "avformat:<path>": geometry from the settings,
 * codec/bitrate/container defaults otherwise. Unknown or empty settings
 * are simply not emitted rather than guessed at. */
- (NSArray<NSString *> *)consumerArguments
{
  NSMutableArray<NSString *> *args =
    [NSMutableArray arrayWithCapacity: 16];

  void (^emit)(NSString *, id) =
    ^(NSString *key, id value)
    {
      if ([value isKindOfClass: [NSNumber class]])
        value = [(NSNumber *) value stringValue];
      NSString *text = [value isKindOfClass: [NSString class]]
        ? value
        : nil;
      if (text.length == 0)
        return;
      [args addObject:
            [NSString stringWithFormat: @"%@=%@", key, text]];
    };

  emit(@"width", _settings[VEExportWidthKey]);
  emit(@"height", _settings[VEExportHeightKey]);
  emit(@"fps", _settings[VEExportFPSKey]);
  emit(@"f", _settings[VEExportFormatKey] ?: @"mp4");

  NSNumber *codecNum = _settings[VEExportCodecKey];
  VEExportGpuType gpuType = [self effectiveGpuType];
  NSString *vcodec = _settings[VEExportVideoCodecKey];
  if (vcodec == nil)
    {
      if (codecNum != nil)
        {
          VEExportCodec codec = [codecNum integerValue];
          switch (codec)
            {
              case VEExportCodecH264:
                vcodec = @"libx264";
                break;
              case VEExportCodecH265:
                vcodec = @"libx265";
                break;
              case VEExportCodecVP9:
                vcodec = @"libvpx-vp9";
                break;
              case VEExportCodecAV1:
                vcodec = @"libaom-av1";
                break;
            }
        }
      else
        {
          switch (gpuType)
            {
              case VEExportGpuTypeVAAPI:
                vcodec = @"h264_vaapi";
                break;
              case VEExportGpuTypeNVENC:
                vcodec = @"h264_nvenc";
                break;
              case VEExportGpuTypeAMF:
                vcodec = @"h264_amf";
                break;
              default:
                vcodec = @"libx264";
                break;
            }
        }
    }
  emit(@"vcodec", vcodec);
  emit(@"acodec", _settings[VEExportAudioCodecKey] ?: @"aac");

  NSNumber *videoBitrateNum = _settings[VEExportVideoBitrateKey];
  if (videoBitrateNum != nil)
    {
      NSInteger vb = [videoBitrateNum integerValue];
      emit(@"vb", [NSString stringWithFormat: @"%ldk", (long)vb]);
    }

  NSNumber *audioBitrateNum = _settings[VEExportAudioBitrateKey];
  if (audioBitrateNum != nil)
    {
      NSInteger ab = [audioBitrateNum integerValue];
      emit(@"ab", [NSString stringWithFormat: @"%ldk", (long)ab]);
    }

  NSNumber *gopNum = _settings[VEExportGOPKey];
  if (gopNum != nil)
    {
      emit(@"g", [gopNum stringValue]);
    }

  if (gpuType == VEExportGpuTypeVAAPI)
    emit(@"low_power", @"1");

  if (gpuType == VEExportGpuTypeNVENC)
    emit(@"preset", @"p4");

  NSNumber *audioOnlyNum = _settings[VEExportAudioOnlyKey];
  if (audioOnlyNum && [audioOnlyNum boolValue])
    {
      emit(@"vcodec", @"none");
      emit(@"vn", @"1");
    }

  return args;
}

#pragma mark - Launch

- (void)start
{
  NSError *launchError = nil;
  NSThread *supervisor = nil;

  [_stateLock lock];
  if (_started || _finished)
    {
      [_stateLock unlock];
      return;
    }
  /* Claim the started flag up front: a failed launch must still produce
   * exactly one completion, and this makes -cancel a no-op until then. */
  _started = YES;
  [_stateLock unlock];

  if (![self prepareLaunch: &launchError supervisor: &supervisor])
    {
      [self finishWithError: launchError];
      return;
    }
  [supervisor start];
}

/* Writes the XML temp file, builds and launches the process, spawns the
 * pipe reader thread; hands back the not-yet-started supervisor thread.
 * Returns NO with a ready-made error on any failure. */
- (BOOL)prepareLaunch:(NSError **)error
           supervisor:(NSThread **)outSupervisor
{
  if (!self.completionHandler)
    NSLog(@"[VEExportTask] WARNING: starting an export without a "
          @"completion handler makes its result unobservable");

  NSString *meltPath = [VEExportTask pathOfExecutable: @"melt"];
  if (!meltPath)
    {
      if (error)
        *error =
          [NSError errorWithDomain: VEMediaEngineErrorDomain
                              code: VEMediaEngineErrorServiceUnavailable
                          userInfo:
                @{ NSLocalizedDescriptionKey:
                     @"The melt command-line renderer could not be "
                     @"found." }];
      return NO;
    }

  NSString *dir =
    [NSTemporaryDirectory()
         stringByAppendingPathComponent:
             [NSString stringWithFormat: @"VideoEdit-export-%@",
                   [NSUUID UUID].UUIDString]];
  if (![[NSFileManager defaultManager]
               createDirectoryAtPath: dir
          withIntermediateDirectories: YES
                               attributes: nil
                                    error: nil])
    {
      if (error)
        *error =
          [NSError errorWithDomain: VEMediaEngineErrorDomain
                              code: VEMediaEngineErrorRenderFailed
                          userInfo:
                @{ NSLocalizedDescriptionKey:
                     @"The export working directory could not be "
                     @"created." }];
      return NO;
    }
  NSString *xmlPath = [dir stringByAppendingPathComponent: @"graph.xml"];
  NSString *finalXML = [self xmlStringWithChapters:[self xmlStringWithWatermark]];
  if (![finalXML writeToFile: xmlPath
                    atomically: YES
                      encoding: NSUTF8StringEncoding
                         error: nil])
    {
      if (error)
        *error =
          [NSError errorWithDomain: VEMediaEngineErrorDomain
                              code: VEMediaEngineErrorRenderFailed
                          userInfo:
                @{ NSLocalizedDescriptionKey:
                     @"The render graph could not be written." }];
      return NO;
    }

  NSTask *task = [NSTask new];
  task.launchPath = meltPath;
  NSMutableArray<NSString *> *arguments =
    [NSMutableArray arrayWithObjects: xmlPath, @"-progress",
          @"-consumer",
          [NSString stringWithFormat: @"avformat:%@", _outputURL.path],
          nil];
  [arguments addObjectsFromArray: [self consumerArguments]];
  task.arguments = arguments;

  VEExportGpuType gpuType = [self effectiveGpuType];
  NSMutableDictionary *env = [NSMutableDictionary dictionaryWithDictionary: [[NSProcessInfo processInfo] environment]];
  switch (gpuType)
    {
      case VEExportGpuTypeVAAPI:
        env[@"LIBVA_DRIVER_NAME"] = @"iHD";
        break;
      case VEExportGpuTypeNVENC:
        env[@"NVIDIA_DRIVER_CAPABILITIES"] = @"video";
        break;
      default:
        break;
    }
  task.environment = env;

  NSPipe *stdoutPipe = [NSPipe pipe];
  NSPipe *stderrPipe = [NSPipe pipe];
  task.standardOutput = stdoutPipe;
  task.standardError = stderrPipe;

  [_stateLock lock];
  _task = task;
  _tempXMLPath = [xmlPath copy];
  _pipeFDs[0] = stdoutPipe.fileHandleForReading.fileDescriptor;
  _pipeFDs[1] = stderrPipe.fileHandleForReading.fileDescriptor;
  _partialLines[0] = [NSMutableString new];
  _partialLines[1] = [NSMutableString new];
  _stderrTail = [NSMutableString new];
  _startedAt = [[NSDate date] retain];
  [_stateLock unlock];

  @try
    {
      [task launch];
    }
  @catch (NSException *exception)
    {
      if (error)
        *error =
          [NSError errorWithDomain: VEMediaEngineErrorDomain
                              code: VEMediaEngineErrorServiceUnavailable
                          userInfo:
                @{ NSLocalizedDescriptionKey:
                     [NSString stringWithFormat:
                                   @"The melt renderer could not be "
                                   @"launched: %@",
                                   exception.reason ?: exception.name]
                 }];
      return NO;
    }

  NSThread *reader =
    [[NSThread alloc] initWithTarget: self
                            selector: @selector(readerThreadMain)
                              object: nil];
  reader.name = @"VEExportTask reader";
  [reader autorelease];

  NSThread *supervisor =
    [[NSThread alloc] initWithTarget: self
                            selector: @selector(supervisorThreadMain)
                              object: nil];
  supervisor.name = @"VEExportTask supervisor";

  /* The reader must already be draining before the supervisor can run:
   * it decides completion from pipe EOF, which only arrives once both
   * pipes have been consumed to the end. */
  [reader start];
  *outSupervisor = supervisor;
  return YES;
}

#pragma mark - Progress plumbing

- (void)deliverProgressOnMain:(NSDictionary *)info
{
  if (!_progressHandler)
    return;
  _progressHandler([info[@"fraction"] doubleValue],
                   [info[@"elapsed"] doubleValue]);
}

- (void)publishProgressFraction:(double)fraction
{
  [_stateLock lock];
  /* Monotonic clamp: out-of-order status reads must never make the UI go
   * backwards mid-export. */
  if (fraction > _progress)
    _progress = fraction;
  double elapsed = -1.0 * [_startedAt timeIntervalSinceNow];
  double snapshot = _progress;
  [_stateLock unlock];

  if (!self.progressHandler)
    return;
  NSDictionary *info =
    @{ @"fraction" : @(snapshot), @"elapsed" : @(elapsed) };
  [self performSelectorOnMainThread: @selector(deliverProgressOnMain:)
                         withObject: info
                      waitUntilDone: NO];
}

#pragma mark - Pipe reading

/* Drains every complete line out of the accumulator; lines end at \n or
 * \r because melt refreshes its status line with bare carriage returns. */
- (void)handleCompleteLinesInBuffer:(NSMutableString *)buffer
                           isStderr:(BOOL)isStderr
{
  NSRange newline = [buffer rangeOfCharacterFromSet:
                                [NSCharacterSet
                                     newlineCharacterSet]];
  while (newline.location != NSNotFound)
    {
      NSString *line = [buffer substringToIndex: newline.location];
      [buffer deleteCharactersInRange:
                  NSMakeRange(0, newline.location + newline.length)];

      if (line.length > 0)
        {
          NSString *percent = VEPercentageInLine(line);
          if (percent)
            [self publishProgressFraction: percent.intValue / 100.0];
          if (isStderr)
            {
              [_stateLock lock];
              [_stderrTail appendString: line];
              [_stderrTail appendString: @"\n"];
              /* Bounded tail: only the last kilobyte matters when melt
               * fails, and long jobs must not grow memory without bound.
               */
              if (_stderrTail.length > 2048)
                [_stderrTail deleteCharactersInRange:
                                NSMakeRange(0, _stderrTail.length
                                                  - 1024)];
              [_stateLock unlock];
            }
        }

      newline = [buffer rangeOfCharacterFromSet:
                            [NSCharacterSet newlineCharacterSet]];
    }
}

- (void)readerThreadMain
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  int fds[2];
  NSMutableString *buffers[2];
  [_stateLock lock];
  fds[0] = _pipeFDs[0];
  fds[1] = _pipeFDs[1];
  buffers[0] = [_partialLines[0] retain];
  buffers[1] = [_partialLines[1] retain];
  [_stateLock unlock];

  int openCount = 2;
  char chunk[4096];
  while (openCount > 0)
    {
      fd_set readSet;
      FD_ZERO(&readSet);
      int maxFD = -1;
      for (int i = 0; i < 2; i++)
        if (fds[i] >= 0)
          {
            FD_SET(fds[i], &readSet);
            if (fds[i] > maxFD)
              maxFD = fds[i];
          }
      if (maxFD < 0)
        break;

      struct timeval timeout = { 0, 200000 };
      int ready = select(maxFD + 1, &readSet, NULL, NULL, &timeout);
      if (ready < 0)
        {
          if (errno == EINTR)
            continue;
          break;
        }
      if (ready == 0)
        continue;

      for (int i = 0; i < 2; i++)
        {
          if (fds[i] < 0 || !FD_ISSET(fds[i], &readSet))
            continue;
          ssize_t got = read(fds[i], chunk, sizeof(chunk));
          if (got <= 0)
            {
              close(fds[i]);
              fds[i] = -1;
              /* Mirror the close into the shared state so the supervisor
               * can see pipe EOF without waiting out its grace timer. */
              [_stateLock lock];
              _pipeFDs[i] = -1;
              [_stateLock unlock];
              openCount--;
              continue;
            }
          /* Raw bytes may split a line mid-way; %.*s appends exactly the
           * chunk without assuming NUL termination. */
          [buffers[i] appendFormat: @"%.*s", (int) got, chunk];
          [self handleCompleteLinesInBuffer: buffers[i]
                                   isStderr: i == 1];
        }
    }

  [buffers[0] release];
  [buffers[1] release];
  [pool release];
}

#pragma mark - Supervision

- (void)deliverCompletionOnMain:(NSDictionary *)info
{
  [_stateLock lock];
  BOOL alreadyDone = _finished;
  _finished = YES;
  [_stateLock unlock];
  /* Exactly-once guarantee even if a future refactor ever double-fires
   * the supervisor path. */
  if (alreadyDone)
    return;

  NSString *tempPath = info[@"tempXML"];
  if (tempPath)
    [[NSFileManager defaultManager] removeItemAtPath: tempPath
                                               error: nil];

  NSError *error = info[@"error"];   /* nil on success */

  if (self.completionHandler)
    self.completionHandler(_outputURL, error);
}

/* Waits for melt to exit (SIGTERM escalation happens via -cancel's
 * graceful window below), confirms the pipes drained, then reports the
 * outcome exactly once on the main thread. */
- (void)supervisorThreadMain
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  [_task waitUntilExit];

  /* Pipe EOF normally precedes process exit by microseconds; the bound
   * exists so a descriptor-inheriting plugin cannot wedge completion. */
  NSDate *graceDeadline =
    [NSDate dateWithTimeIntervalSinceNow: 2.0];
  while ([[NSDate date] compare: graceDeadline] == NSOrderedAscending)
    {
      [_stateLock lock];
      BOOL pipesDrained = _pipeFDs[0] == -1 && _pipeFDs[1] == -1;
      [_stateLock unlock];
      if (pipesDrained)
        break;
      [NSThread sleepForTimeInterval: 0.05];
    }

  [_stateLock lock];
  /* GNUstep NSTask reports the plain exit code, not the raw wait status.
   */
  int exitCode = [_task terminationStatus];
  BOOL wasCancelled = _cancelled;
  NSString *tempPath = [[_tempXMLPath copy] autorelease];
  NSString *stderrTail =
    [[[_stderrTail copy] autorelease]
      stringByReplacingOccurrencesOfString: @"\r" withString: @"\n"];
  [_stateLock unlock];

  NSError *error = nil;
  if (wasCancelled)
    {
      error =
        [NSError errorWithDomain: VEMediaEngineErrorDomain
                            code: VEMediaEngineErrorCancelled
                        userInfo:
              @{ NSLocalizedDescriptionKey:
                   @"The export was cancelled." }];
    }
  else if (exitCode != 0)
    {
      error =
        [NSError errorWithDomain: VEMediaEngineErrorDomain
                            code: VEMediaEngineErrorRenderFailed
                        userInfo:
              @{ NSLocalizedDescriptionKey:
                   [NSString stringWithFormat:
                                 @"The exporter exited with status %d.",
                                 exitCode],
                 NSLocalizedRecoverySuggestionErrorKey:
                   stderrTail }];
    }
  else if (_outputURL.path.length == 0
           || ![[NSFileManager defaultManager]
                       fileExistsAtPath: _outputURL.path])
    {
      error =
        [NSError errorWithDomain: VEMediaEngineErrorDomain
                            code: VEMediaEngineErrorRenderFailed
                        userInfo:
              @{ NSLocalizedDescriptionKey:
                   @"The exporter reported success but produced no "
                   @"output file." }];
    }

  NSMutableDictionary *info =
    [NSMutableDictionary dictionaryWithObjectsAndKeys:
          tempPath, @"tempXML", nil];
  if (error)
    info[@"error"] = error;

  [self performSelectorOnMainThread: @selector(deliverCompletionOnMain:)
                         withObject: info
                      waitUntilDone: NO];
  [pool release];
}

- (void)finishWithError:(NSError *)error
{
  /* Launch-time failures never had a process, but the temp XML may exist
   * and the completion contract still holds. */
  [_stateLock lock];
  NSString *tempPath = [_tempXMLPath autorelease];
  _tempXMLPath = nil;
  [_stateLock unlock];

  NSMutableDictionary *info =
    [NSMutableDictionary dictionaryWithObject:
          error ?: [NSError errorWithDomain: VEMediaEngineErrorDomain
                                       code:
                                         VEMediaEngineErrorRenderFailed
                                   userInfo:
                        @{ NSLocalizedDescriptionKey:
                             @"The export could not be started." }]
                                       forKey: @"error"];
  if (tempPath)
    {
      [[NSFileManager defaultManager] removeItemAtPath: tempPath
                                                 error: nil];
      info[@"tempXML"] = tempPath;
    }

  [_stateLock lock];
  BOOL alreadyDone = _finished;
  _finished = YES;
  [_stateLock unlock];
  if (!alreadyDone)
    [self performSelectorOnMainThread:
                @selector(deliverCompletionOnMain:) withObject: info
                                          waitUntilDone: NO];
}

#pragma mark - Cancellation

- (void)cancel
{
  [_stateLock lock];
  if (!_started || _finished || _cancelled || ![_task isRunning])
    {
      [_stateLock unlock];
      return;
    }
  _cancelled = YES;
  [_task terminate];   /* SIGTERM; melt shuts its encoder down cleanly */
  [_stateLock unlock];
}

@end
