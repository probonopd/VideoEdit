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

/* FFmpeg name of the codec's encoder for a GPU API; nil where that API
 * has none. */
static NSString *VEHardwareEncoderName(VEExportCodec codec,
                                       VEExportGpuType gpuType)
{
  NSString *api = nil;
  switch (gpuType)
    {
      case VEExportGpuTypeVAAPI: api = @"vaapi"; break;
      case VEExportGpuTypeNVENC: api = @"nvenc"; break;
      case VEExportGpuTypeAMF: api = @"amf"; break;
      default: return nil;
    }
  NSString *family = nil;
  switch (codec)
    {
      case VEExportCodecH264: family = @"h264"; break;
      case VEExportCodecH265: family = @"hevc"; break;
      case VEExportCodecVP9:
        /* FFmpeg only has a VA-API VP9 encoder. */
        if (gpuType != VEExportGpuTypeVAAPI)
          return nil;
        family = @"vp9";
        break;
      case VEExportCodecAV1: family = @"av1"; break;
    }
  if (!family)
    return nil;
  return [NSString stringWithFormat: @"%@_%@", family, api];
}

static NSString *VESoftwareEncoderName(VEExportCodec codec)
{
  switch (codec)
    {
      case VEExportCodecH265: return @"libx265";
      case VEExportCodecVP9: return @"libvpx-vp9";
      case VEExportCodecAV1: return @"libaom-av1";
      case VEExportCodecH264: break;
    }
  return @"libx264";
}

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
  _settings = [(settings ?: @{}) copy];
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
  [_xmlString release];
  [_outputURL release];
  [_settings release];
  [_progressHandler release];
  [_completionHandler release];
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

- (VEExportGpuType)requestedGpuType
{
  /* Hardware encoding is opt-in: ExportPanel omits the key for "None". */
  NSNumber *gpuTypeNum = _settings[VEExportGpuTypeKey];
  return gpuTypeNum ? [gpuTypeNum integerValue] : VEExportGpuTypeNone;
}

- (VEExportCodec)requestedCodec
{
  NSNumber *codecNum = _settings[VEExportCodecKey];
  return codecNum ? [codecNum integerValue] : VEExportCodecH264;
}

/* GPU APIs worth probing, in order of preference. */
- (NSArray<NSNumber *> *)hardwareCandidates
{
  VEExportGpuType requested = [self requestedGpuType];
  if (requested == VEExportGpuTypeNone)
    return @[];
  if (requested != VEExportGpuTypeAuto)
    return @[ @(requested) ];
  NSMutableArray<NSNumber *> *candidates = [NSMutableArray array];
  if ([VEExportTask nvencAvailable])
    [candidates addObject: @(VEExportGpuTypeNVENC)];
  if ([VEExportTask vaapiAvailable])
    [candidates addObject: @(VEExportGpuTypeVAAPI)];
  return candidates;
}

/* Encodes a few black frames through the export's own consumer arguments
 * with audio off, so only the video encoder is judged. melt exits 0 with
 * a file when the encoder opened; otherwise it crashes or fails. */
- (BOOL)probeMelt:(NSString *)meltPath
        arguments:(NSArray<NSString *> *)consumerArguments
        directory:(NSString *)dir
{
  NSString *probePath =
    [dir stringByAppendingPathComponent: @"encoder-probe"];
  NSMutableArray<NSString *> *arguments =
    [NSMutableArray arrayWithObjects: @"-silent", @"color:black", @"out=4",
          @"-consumer",
          [@"avformat:" stringByAppendingString: probePath], nil];
  [arguments addObjectsFromArray: consumerArguments];
  [arguments addObject: @"an=1"];

  NSTask *probe = [[NSTask new] autorelease];
  probe.launchPath = meltPath;
  probe.arguments = arguments;
  probe.standardOutput = [NSFileHandle fileHandleWithNullDevice];
  probe.standardError = [NSFileHandle fileHandleWithNullDevice];
  @try
    {
      [probe launch];
    }
  @catch (NSException *exception)
    {
      return NO;
    }
  [probe waitUntilExit];

  /* A crash reports the signal number as status, so 0 means a clean
   * exit. */
  NSFileManager *fm = [NSFileManager defaultManager];
  BOOL encoded = [probe terminationStatus] == 0
    && [fm fileExistsAtPath: probePath];
  [fm removeItemAtPath: probePath error: nil];
  return encoded;
}

/* Consumer arguments with the video encoder this export will use. A
 * hardware encoder is only chosen after a probe encode with the very
 * same arguments succeeded: a render device says nothing about whether
 * its driver accepts these settings (CQP-only VA-API drivers reject any
 * bitrate), and melt crashes mid-export when an encoder fails to open.
 * Auto then encodes in software; an explicit choice fails the export. */
- (NSArray<NSString *> *)consumerArgumentsProbingWithMelt:(NSString *)meltPath
                                                directory:(NSString *)dir
                                                    error:(NSError **)error
{
  NSString *explicitEncoder = _settings[VEExportVideoCodecKey];
  if (explicitEncoder || [_settings[VEExportAudioOnlyKey] boolValue])
    return [self consumerArgumentsWithVideoEncoder: explicitEncoder
                                           gpuType: VEExportGpuTypeNone];

  VEExportCodec codec = [self requestedCodec];
  NSString *rejected = nil;
  for (NSNumber *candidate in [self hardwareCandidates])
    {
      VEExportGpuType gpuType = [candidate integerValue];
      NSString *encoder = VEHardwareEncoderName(codec, gpuType);
      if (!encoder)
        continue;
      NSArray<NSString *> *arguments =
        [self consumerArgumentsWithVideoEncoder: encoder gpuType: gpuType];
      if ([self probeMelt: meltPath arguments: arguments directory: dir])
        return arguments;
      rejected = encoder;
    }

  VEExportGpuType requested = [self requestedGpuType];
  if (requested != VEExportGpuTypeNone && requested != VEExportGpuTypeAuto)
    {
      NSString *reason = rejected
        ? [NSString stringWithFormat:
                        @"The hardware encoder %@ cannot encode with these "
                        @"settings on this system.", rejected]
        : @"The selected GPU acceleration has no encoder for this codec.";
      if (error)
        *error =
          [NSError errorWithDomain: VEMediaEngineErrorDomain
                              code: VEMediaEngineErrorServiceUnavailable
                          userInfo: @{ NSLocalizedDescriptionKey: reason }];
      return nil;
    }
  return [self consumerArgumentsWithVideoEncoder: VESoftwareEncoderName(codec)
                                         gpuType: VEExportGpuTypeNone];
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

/* Consumer options after "avformat:<path>" for the given video encoder.
 * Unknown or empty settings are simply not emitted rather than guessed
 * at. */
- (NSArray<NSString *> *)consumerArgumentsWithVideoEncoder:(NSString *)encoder
                                                   gpuType:(VEExportGpuType)gpuType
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
  /* "r" and not "fps": the consumer's fps property is read-only, it
   * reports the profile's rate. The graph is already built for this rate,
   * so this only pins what the encoder writes. */
  emit(@"r", _settings[VEExportFPSKey]);
  emit(@"f", _settings[VEExportFormatKey] ?: @"mp4");

  if ([_settings[VEExportAudioOnlyKey] boolValue])
    {
      emit(@"vcodec", @"none");
      emit(@"vn", @"1");
    }
  else
    {
      emit(@"vcodec", encoder);
      NSNumber *videoBitrateNum = _settings[VEExportVideoBitrateKey];
      if (videoBitrateNum != nil)
        emit(@"vb", [NSString stringWithFormat: @"%ldk",
                              (long) [videoBitrateNum integerValue]]);
      emit(@"g", _settings[VEExportGOPKey]);
      /* NVENC's own preset naming; every other encoder rejects "p4". */
      if (gpuType == VEExportGpuTypeNVENC)
        emit(@"preset", @"p4");
    }

  emit(@"acodec", _settings[VEExportAudioCodecKey] ?: @"aac");
  NSNumber *audioBitrateNum = _settings[VEExportAudioBitrateKey];
  if (audioBitrateNum != nil)
    emit(@"ab", [NSString stringWithFormat: @"%ldk",
                          (long) [audioBitrateNum integerValue]]);

  return args;
}

#pragma mark - Launch

- (void)start
{
  [_stateLock lock];
  if (_started || _finished)
    {
      [_stateLock unlock];
      return;
    }
  /* Claim the started flag up front: a failed launch must still produce
   * exactly one completion, and -cancel must work before melt runs. */
  _started = YES;
  [_stateLock unlock];

  if (!self.completionHandler)
    NSLog(@"[VEExportTask] WARNING: starting an export without a "
          @"completion handler makes its result unobservable");

  /* Encoder probes and the melt launch take noticeable time, so none of
   * it may block the calling (usually main) thread. */
  NSThread *supervisor =
    [[NSThread alloc] initWithTarget: self
                            selector: @selector(supervisorThreadMain)
                              object: nil];
  supervisor.name = @"VEExportTask supervisor";
  [supervisor start];
  [supervisor release];
}

/* Runs on the supervisor thread: writes the XML temp file, picks the
 * video encoder, launches melt and spawns the pipe reader thread.
 * Returns NO with a ready-made error on failure, or NO without one when
 * the export was cancelled before melt started. */
- (BOOL)launchExport:(NSError **)error
{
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
  [_stateLock lock];
  _tempXMLPath = [xmlPath copy];
  [_stateLock unlock];

  NSArray<NSString *> *consumerArguments =
    [self consumerArgumentsProbingWithMelt: meltPath
                                 directory: dir
                                     error: error];
  if (!consumerArguments)
    return NO;

  NSTask *task = [NSTask new];
  task.launchPath = meltPath;
  NSMutableArray<NSString *> *arguments =
    [NSMutableArray arrayWithObjects: xmlPath, @"-progress",
          @"-consumer",
          [NSString stringWithFormat: @"avformat:%@", _outputURL.path],
          nil];
  [arguments addObjectsFromArray: consumerArguments];
  task.arguments = arguments;

  NSPipe *stdoutPipe = [NSPipe pipe];
  NSPipe *stderrPipe = [NSPipe pipe];
  task.standardOutput = stdoutPipe;
  task.standardError = stderrPipe;

  [_stateLock lock];
  if (_cancelled)
    {
      [_stateLock unlock];
      [task release];
      return NO;
    }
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
      [task release];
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

  [_stateLock lock];
  _task = task;
  /* A -cancel that arrived during the launch had no process to stop. */
  if (_cancelled)
    [task terminate];
  [_stateLock unlock];

  /* The reader must already be draining before the supervisor waits: it
   * decides completion from pipe EOF, which only arrives once both pipes
   * have been consumed to the end. */
  NSThread *reader =
    [[NSThread alloc] initWithTarget: self
                            selector: @selector(readerThreadMain)
                              object: nil];
  reader.name = @"VEExportTask reader";
  [reader start];
  [reader release];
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

/* Waits for melt to exit and confirms the pipes drained; returns nil on
 * success. */
- (NSError *)errorAfterMeltExits
{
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
  NSString *stderrTail =
    [[[_stderrTail copy] autorelease]
      stringByReplacingOccurrencesOfString: @"\r" withString: @"\n"];
  [_stateLock unlock];

  if (exitCode != 0)
    return
      [NSError errorWithDomain: VEMediaEngineErrorDomain
                          code: VEMediaEngineErrorRenderFailed
                      userInfo:
            @{ NSLocalizedDescriptionKey:
                 [NSString stringWithFormat:
                               @"The exporter exited with status %d.",
                               exitCode],
               NSLocalizedRecoverySuggestionErrorKey:
                 stderrTail }];
  if (_outputURL.path.length == 0
      || ![[NSFileManager defaultManager] fileExistsAtPath: _outputURL.path])
    return
      [NSError errorWithDomain: VEMediaEngineErrorDomain
                          code: VEMediaEngineErrorRenderFailed
                      userInfo:
            @{ NSLocalizedDescriptionKey:
                 @"The exporter reported success but produced no "
                 @"output file." }];
  return nil;
}

/* Owns the whole export off the main thread so that every outcome, a
 * failed launch included, ends in exactly one completion report. */
- (void)supervisorThreadMain
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  NSError *launchError = nil;
  NSError *error = [self launchExport: &launchError]
    ? [self errorAfterMeltExits]
    : launchError;

  [_stateLock lock];
  BOOL wasCancelled = _cancelled;
  NSString *tempPath = [[_tempXMLPath copy] autorelease];
  [_stateLock unlock];

  if (wasCancelled)
    error =
      [NSError errorWithDomain: VEMediaEngineErrorDomain
                          code: VEMediaEngineErrorCancelled
                      userInfo:
            @{ NSLocalizedDescriptionKey: @"The export was cancelled." }];

  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  if (tempPath)
    info[@"tempXML"] = tempPath;
  if (error)
    info[@"error"] = error;

  [self performSelectorOnMainThread: @selector(deliverCompletionOnMain:)
                         withObject: info
                      waitUntilDone: NO];
  [pool release];
}

#pragma mark - Cancellation

- (void)cancel
{
  [_stateLock lock];
  /* A melt that already exited on its own finished the export; calling
   * that cancelled would discard a good file. */
  if (!_started || _finished || _cancelled
      || (_task && ![_task isRunning]))
    {
      [_stateLock unlock];
      return;
    }
  /* Before launch there is no process yet; the supervisor sees the flag
   * and never starts melt. */
  _cancelled = YES;
  [_task terminate];   /* SIGTERM; melt shuts its encoder down cleanly */
  [_stateLock unlock];
}

@end
