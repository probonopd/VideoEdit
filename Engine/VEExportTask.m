/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEExportTask.h"
#import "VEToolLocator.h"
#import "NSTask+VELaunch.h"

#import <ctype.h>
#import <errno.h>
#import <signal.h>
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
NSString * const VEExportEncoderPresetKey = @"encoderPreset";
NSString * const VEExportWatermarkEnabledKey = @"watermarkEnabled";
NSString * const VEExportWatermarkTextKey = @"watermarkText";
NSString * const VEExportWatermarkImagePathKey = @"watermarkImagePath";
NSString * const VEExportWatermarkPositionKey = @"watermarkPosition";
NSString * const VEExportWatermarkOpacityKey = @"watermarkOpacity";
NSString * const VEExportAudioOnlyKey = @"audioOnly";
NSString * const VEExportIncludeChaptersKey = @"includeChapters";
NSString * const VEExportConsumerArgumentsKey = @"consumerArguments";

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

/* The encoders that can write a codec without a GPU, the best one first,
 * each with the settings it needs to be usable. For AV1 that is speed:
 * the reference encoder takes eight times as long as the film even for a
 * small picture. */
static NSArray<NSArray<NSString *> *> *VESoftwareEncoders(VEExportCodec codec)
{
  switch (codec)
    {
      case VEExportCodecH264: return @[ @[ @"libx264" ] ];
      case VEExportCodecH265: return @[ @[ @"libx265" ] ];
      case VEExportCodecVP9: return @[ @[ @"libvpx-vp9" ] ];
      case VEExportCodecAV1:
        return @[ @[ @"libsvtav1", @"preset=8" ],
                  @[ @"librav1e", @"speed=8" ],
                  @[ @"libaom-av1", @"cpu-used=6", @"row-mt=1" ] ];
    }
  return @[];
}

/* Whether an encoder writes 8 bit pictures with a colour sample for every
 * four pixels unless it is told otherwise. Only the ones that are known
 * to: an encoder of a graphics card wants its pictures in its own way. */
static BOOL VEEncoderTakesQuarterChroma(NSString *encoder)
{
  return [@[ @"libx264", @"libx265", @"libvpx-vp9", @"libsvtav1",
             @"librav1e", @"libaom-av1" ] containsObject: encoder ?: @""];
}

static NSString *VECodecName(VEExportCodec codec)
{
  switch (codec)
    {
      case VEExportCodecH264: return @"H.264";
      case VEExportCodecH265: return @"H.265";
      case VEExportCodecVP9: return @"VP9";
      case VEExportCodecAV1: return @"AV1";
    }
  return @"";
}

static NSError *VEExportError(VEMediaEngineError code, NSString *message)
{
  return [NSError errorWithDomain: VEMediaEngineErrorDomain
                             code: code
                         userInfo: @{ NSLocalizedDescriptionKey: message }];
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

/* How long melt may stand still before its first frame until it is started
 * again. Every further run may twice as long and the last one forever, so
 * that no computer is too slow for its film. */
static NSTimeInterval VEPatience = 15.0;
static const int kMostRuns = 5;

/* The processor time that a process has used, in seconds; 0 if it is gone.
 * ps writes it as [[days-]hours:]minutes:seconds, some with fractions. */
static double VEProcessorTime(int process)
{
  NSTask *ps = [[NSTask new] autorelease];
  NSPipe *output = [NSPipe pipe];
  ps.launchPath = [VEToolLocator pathOfExecutable: @"ps"];
  if (ps.launchPath == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"ps was not found"];
  ps.arguments = @[ @"-o", @"time=", @"-p",
                    [NSString stringWithFormat: @"%d", process] ];
  ps.standardOutput = output;
  ps.standardError = [NSFileHandle fileHandleWithNullDevice];
  [ps launchRegistered];
  NSData *data = [[output fileHandleForReading] readDataToEndOfFile];
  [ps waitUntilExit];
  NSString *text = [[[NSString alloc] initWithData: data
    encoding: NSASCIIStringEncoding] autorelease];
  double days = 0.0, seconds = 0.0;
  NSRange dash = [text rangeOfString: @"-"];
  if (dash.location != NSNotFound)
    {
      days = [[text substringToIndex: dash.location] doubleValue];
      text = [text substringFromIndex: NSMaxRange(dash)];
    }
  for (NSString *part in [text componentsSeparatedByString: @":"])
    seconds = seconds * 60.0 + [part doubleValue];
  return days * 86400.0 + seconds;
}

/* Sees whether a melt that has just been started does anything. */
@interface VEStartWatch : NSObject
{
  NSTask *_task;
  NSString *_path;
  NSTimeInterval _patience;
  NSDate *_since;
  double _processorTime;
  unsigned long long _size;
}
- (id)initWithTask:(NSTask *)task file:(NSString *)path
          patience:(NSTimeInterval)patience;

/* YES when it has neither calculated nor written for as long as the
 * patience lasts. */
- (BOOL)standsStill;
@end

@implementation VEStartWatch

- (id)initWithTask:(NSTask *)task file:(NSString *)path
          patience:(NSTimeInterval)patience
{
  self = [super init];
  if (self != nil)
    {
      _task = [task retain];
      _path = [path copy];
      _patience = patience;
      _since = [NSDate new];
    }
  return self;
}

- (void)dealloc
{
  [_task release];
  [_path release];
  [_since release];
  [super dealloc];
}

- (BOOL)standsStill
{
  if (-[_since timeIntervalSinceNow] < _patience)
    return NO;
  unsigned long long size = [[[NSFileManager defaultManager]
    attributesOfItemAtPath: _path error: NULL] fileSize];
  double processorTime = VEProcessorTime([_task processIdentifier]);
  /* A melt that waits for its end looks around now and then, which takes a
   * thousandth of the time. */
  BOOL still = size == _size
    && processorTime - _processorTime < _patience * 0.02;
  _size = size;
  _processorTime = processorTime;
  [_since release];
  _since = [NSDate new];
  return still;
}

@end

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
  /* They own the descriptors: only they may close them. */
  NSFileHandle *_pipeHandles[2];
  NSMutableString *_partialLines[2];
  NSMutableString *_stderrTail;

  NSString *_workingDirectory;
  NSArray<NSString *> *_meltArguments;
  BOOL _begun;   /* melt has told of a frame */
  BOOL _hung;    /* it never did, and was ended */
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
  NSString *preset = _settings[VEExportEncoderPresetKey];
  if (preset != nil
      && ![@[ @"veryfast", @"faster", @"fast", @"medium", @"slow" ]
            containsObject: preset])
    [NSException raise: NSInvalidArgumentException
                format: @"There is no encoder preset %@", preset];
  _stateLock = [NSLock new];
  _pipeFDs[0] = -1;
  _pipeFDs[1] = -1;
  return self;
}

- (void)dealloc
{
  [_stateLock lock];
  NSTask *task = _task;
  [_stateLock unlock];

  /* A task deallocated mid-run would orphan a running process; tearing it
   * down here keeps the system consistent even against misuse. */
  if (task && task.isRunning)
    [task terminate];
  [task release];
  [self removeFiles];
  [_partialLines[0] release];
  [_partialLines[1] release];
  [_stderrTail release];
  [_startedAt release];
  [_workingDirectory release];
  [_meltArguments release];
  [_stateLock release];
  [_xmlString release];
  [_outputURL release];
  [_settings release];
  [_progressHandler release];
  [_completionHandler release];
  [_pipeHandles[0] release];
  [_pipeHandles[1] release];
  [super dealloc];
}

/* What the graph says about itself in its XML. */
- (NSString *)graphText:(NSString *)pattern
{
  NSRegularExpression *expression =
    [NSRegularExpression regularExpressionWithPattern: pattern options: 0
                                                error: NULL];
  NSTextCheckingResult *match =
    [expression firstMatchInString: _xmlString options: 0
                             range: NSMakeRange(0, [_xmlString length])];
  return match == nil ? nil
    : [_xmlString substringWithRange: [match rangeAtIndex: 1]];
}

/* An attribute of the graph's profile, such as "width". */
- (NSString *)graphProfile:(NSString *)name
{
  return [self graphText: [NSString stringWithFormat:
                            @"<profile[^>]* %@=\"([^\"]+)\"", name]];
}

/* The graph is built for one size and rate. Settings that ask for another
 * one would be ignored. */
- (BOOL)settingsMatchGraph
{
  double rate = [[self graphProfile: @"frame_rate_num"] doubleValue]
    / MAX(1.0, [[self graphProfile: @"frame_rate_den"] doubleValue]);
  NSNumber *width = _settings[VEExportWidthKey];
  NSNumber *height = _settings[VEExportHeightKey];
  NSNumber *fps = _settings[VEExportFPSKey];
  return (width == nil || [width intValue]
                            == [[self graphProfile: @"width"] intValue])
    && (height == nil || [height intValue]
                           == [[self graphProfile: @"height"] intValue])
    && (fps == nil || fabs([fps doubleValue] - rate) < 0.001);
}

/* The files of the graph and the working directory. */
- (void)removeFiles
{
  NSFileManager *fm = [NSFileManager defaultManager];
  [_stateLock lock];
  NSString *working = [[_workingDirectory retain] autorelease];
  [_stateLock unlock];
  if (working != nil)
    [fm removeItemAtPath: working error: NULL];

  NSString *files = [self graphText: [NSString stringWithFormat:
    @"<property name=\"%@\">([^<]+)</property>",
    [NSRegularExpression escapedPatternForString: VEGraphFilesProperty]]];
  /* Only what is surely the engine's. */
  if ([[files lastPathComponent] hasPrefix: VEGraphFilesPrefix])
    [fm removeItemAtPath: files error: NULL];
}

#pragma mark - State

- (BOOL)isRunning
{
  [_stateLock lock];
  BOOL running = _started && !_finished;
  [_stateLock unlock];
  return running;
}

- (NSArray<NSString *> *)meltArguments
{
  [_stateLock lock];
  NSArray<NSString *> *arguments = [[_meltArguments retain] autorelease];
  [_stateLock unlock];
  return arguments;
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
  return [VEToolLocator pathOfExecutable: name];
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

/* For tests. */
+ (void)setPatience:(NSTimeInterval)seconds
{
  VEPatience = seconds;
}

- (BOOL)isCancelled
{
  [_stateLock lock];
  BOOL cancelled = _cancelled;
  [_stateLock unlock];
  return cancelled;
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
  /* The probe has no graph that would say how large the picture is, and that
   * it is progressive: melt starts with interlaced, which H.264 cannot write
   * at every height. */
  for (NSString *name in @[ @"width", @"height", @"progressive" ])
    if ([self graphProfile: name] != nil)
      [arguments addObject: [NSString stringWithFormat: @"%@=%@", name,
                                      [self graphProfile: name]]];
  [arguments addObjectsFromArray: consumerArguments];
  [arguments addObject: @"an=1"];

  /* It can hang, or write nothing, as the export can (see -wroteNothing). */
  for (int run = 0; run < kMostRuns && ![self isCancelled]; run++)
    {
      NSTask *probe = [[NSTask new] autorelease];
      probe.launchPath = meltPath;
      probe.arguments = arguments;
      probe.standardOutput = [NSFileHandle fileHandleWithNullDevice];
      probe.standardError = [NSFileHandle fileHandleWithNullDevice];
      @try
        {
          [probe launchRegistered];
        }
      @catch (NSException *exception)
        {
          return NO;
        }
      VEStartWatch *watch = [[[VEStartWatch alloc] initWithTask: probe
        file: probePath patience: VEPatience * (1 << run)] autorelease];
      while ([probe isRunning] && ![watch standsStill]
             && ![self isCancelled])
        [NSThread sleepForTimeInterval: 0.02];
      BOOL ended = ![probe isRunning];
      if (!ended)
        kill([probe processIdentifier], SIGKILL);
      [probe waitUntilExit];

      /* A crash reports the signal number as status, so 0 means a clean
       * exit. */
      NSFileManager *fm = [NSFileManager defaultManager];
      BOOL wrote = [[fm attributesOfItemAtPath: probePath error: NULL]
                     fileSize] > 0;
      [fm removeItemAtPath: probePath error: nil];
      if (ended && ([probe terminationStatus] != 0 || wrote))
        return wrote && [probe terminationStatus] == 0;
    }
  return NO;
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
                        _(@"The hardware encoder %@ cannot encode with these "
                          @"settings on this system."), rejected]
        : _(@"The selected GPU acceleration has no encoder for this codec.");
      if (error)
        *error = VEExportError(VEMediaEngineErrorServiceUnavailable, reason);
      return nil;
    }

  for (NSArray<NSString *> *encoder in VESoftwareEncoders(codec))
    {
      NSArray<NSString *> *arguments =
        [[self consumerArgumentsWithVideoEncoder: encoder[0]
                                         gpuType: VEExportGpuTypeNone]
          arrayByAddingObjectsFromArray:
            [encoder subarrayWithRange: NSMakeRange(1, [encoder count] - 1)]];
      if ([self probeMelt: meltPath arguments: arguments directory: dir])
        return arguments;
    }
  if (error)
    *error = VEExportError(VEMediaEngineErrorServiceUnavailable,
      [NSString stringWithFormat:
        _(@"No %@ encoder on this system can write these settings."),
        VECodecName(codec)]);
  return nil;
}

/* The graph with the watermark over the finished picture. A text is a
 * twentieth of the frame high and an image a fifth of it large, each a
 * little away from the edges; one that is too long is made smaller. */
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

  BOOL left = position == VEExportWatermarkPositionTopLeft
    || position == VEExportWatermarkPositionBottomLeft;
  BOOL top = position == VEExportWatermarkPositionTopLeft
    || position == VEExportWatermarkPositionTopRight;
  BOOL middle = position == VEExportWatermarkPositionCenter;
  NSString *halign = middle ? @"center" : left ? @"left" : @"right";
  NSString *valign = middle ? @"middle" : top ? @"top" : @"bottom";

  NSString *service = nil;
  NSDictionary<NSString *, NSString *> *settings = nil;
  if (watermarkText.length > 0)
    {
      int height = [[self graphProfile: @"height"] intValue];
      service = @"text";
      settings = @{
        @"argument": watermarkText,
        @"geometry": [NSString stringWithFormat:
          @"3%%/3%%:94%%x94%%:%d%%", (int)lround(opacity * 100.0)],
        @"halign": halign,
        @"valign": valign,
        @"size": [NSString stringWithFormat: @"%d", MAX(8, height / 20)],
        @"weight": @"700",
        @"fgcolour": @"0xffffffff",
        @"bgcolour": @"0x00000000",
        @"olcolour": @"0x000000ff",
        @"outline": [NSString stringWithFormat: @"%d", MAX(1, height / 360)]
      };
    }
  else if (watermarkImagePath.length > 0)
    {
      service = @"watermark";
      settings = @{
        @"resource": watermarkImagePath,
        @"composite.rect": [NSString stringWithFormat:
          @"%d%%/%d%%:20%%x20%%:%d%%", middle ? 40 : left ? 3 : 77,
          middle ? 40 : top ? 3 : 77, (int)lround(opacity * 100.0)],
        @"composite.halign": halign,
        @"composite.valign": valign,
        @"composite.fill": @"1"
      };
    }
  else
    return _xmlString;

  NSMutableString *filter =
    [NSMutableString stringWithFormat: @"<filter mlt_service=\"%@\">", service];
  for (NSString *name in settings)
    [filter appendFormat: @"<property name=\"%@\">%@</property>", name,
            [self escapeXMLString: settings[name]]];
  [filter appendString: @"</filter>"];

  /* The film is the last tractor; transitions are tractors before it. */
  NSRange end = [_xmlString rangeOfString: @"</tractor>"
                                  options: NSBackwardsSearch];
  if (end.location == NSNotFound)
    [NSException raise: NSInvalidArgumentException
                format: @"The render graph has no film in it"];
  return [_xmlString stringByReplacingCharactersInRange:
                       NSMakeRange(end.location, 0)
                                             withString: filter];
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

/* How long the film is: the graph's first producer lies under all of it. */
- (double)graphSeconds
{
  double rate = [[self graphProfile: @"frame_rate_num"] doubleValue]
    / MAX(1.0, [[self graphProfile: @"frame_rate_den"] doubleValue]);
  double frames = [[self graphText:
    @"<property name=\"length\">([0-9]+)</property>"] doubleValue];
  return rate > 0.0 ? frames / rate : 0.0;
}

/* Consumer options after "avformat:<path>" for the given video encoder.
 * Unknown or empty settings are simply not emitted rather than guessed
 * at. Size and rate are not among them: they are in the graph, and melt
 * that is given one of them leaves everything else about the picture at
 * its default, which is interlaced PAL with pixels that are not square. */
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

  NSString *container = _settings[VEExportFormatKey] ?: @"mp4";
  emit(@"f", container);
  /* The index goes to the beginning, or a web page shows nothing before the
   * whole file is there. */
  if ([@[ @"mp4", @"mov", @"ipod" ] containsObject: container])
    emit(@"movflags", @"+faststart");

  if ([_settings[VEExportAudioOnlyKey] boolValue])
    {
      emit(@"vcodec", @"none");
      emit(@"vn", @"1");
      /* Without this melt still reads and renders every picture of the
       * film and throws it away. */
      emit(@"video_off", @"1");
    }
  else
    {
      emit(@"vcodec", encoder);
      /* These encoders take the picture with a quarter of the colour
       * samples, which is how nearly every file has it. Unless melt is
       * told so it makes half of them first and the encoder's side a
       * quarter again: two conversions for every frame, and colours that
       * were resampled twice. */
      if (VEEncoderTakesQuarterChroma(encoder))
        {
          emit(@"pix_fmt", @"yuv420p");
          emit(@"mlt_image_format", @"yuv420p");
        }
      /* The other name of H.265 in these files, hev1, which is the one the
       * muxer takes by itself, is not opened by many players. */
      NSString *format = _settings[VEExportFormatKey] ?: @"mp4";
      if (([encoder hasPrefix: @"hevc"] || [encoder isEqualToString: @"libx265"])
          && [@[ @"mp4", @"mov" ] containsObject: format])
        emit(@"vtag", @"hvc1");
      NSNumber *videoBitrateNum = _settings[VEExportVideoBitrateKey];
      if (videoBitrateNum != nil)
        {
          double kbps = [videoBitrateNum doubleValue];
          emit(@"vb", [NSString stringWithFormat: @"%ldk", lround(kbps)]);
          /* An encoder makes up for a costly scene later in the film. The
           * shorter the film, the less there is of later, so the peak and
           * the buffer (VBV) that it may be exceeded by grow with the
           * length: from a constant bitrate to twice the average at one
           * minute. SVT-AV1 refuses a peak together with an average. */
          double seconds = [self graphSeconds];
          if (![encoder isEqualToString: @"libsvtav1"])
            {
              /* libvpx heeds neither unless the bitrate is constant. */
              BOOL constant = [encoder isEqualToString: @"libvpx-vp9"]
                && seconds < 60.0;
              double peak = constant ? kbps
                : kbps * (1.0 + MIN(1.0, seconds / 60.0));
              emit(@"maxrate", [NSString stringWithFormat: @"%ldk",
                                         lround(peak)]);
              if (constant)
                emit(@"minrate", [NSString stringWithFormat: @"%ldk",
                                           lround(peak)]);
              emit(@"bufsize", [NSString stringWithFormat: @"%ldk",
                lround(kbps * MIN(2.0, MAX(0.5, seconds / 4.0)))]);
            }
        }
      emit(@"g", _settings[VEExportGOPKey]);
      /* How much time x264 spends on a frame. Other encoders have other
       * names for it, or the same names for something else. */
      if ([encoder isEqualToString: @"libx264"])
        emit(@"preset", _settings[VEExportEncoderPresetKey]);
      /* NVENC's own preset naming; every other encoder rejects "p4". */
      if (gpuType == VEExportGpuTypeNVENC)
        emit(@"preset", @"p4");
    }

  emit(@"acodec", _settings[VEExportAudioCodecKey] ?: @"aac");
  NSNumber *audioBitrateNum = _settings[VEExportAudioBitrateKey];
  if (audioBitrateNum != nil)
    emit(@"ab", [NSString stringWithFormat: @"%ldk",
                          (long) [audioBitrateNum integerValue]]);

  [args addObjectsFromArray: _settings[VEExportConsumerArgumentsKey] ?: @[]];
  return args;
}

#pragma mark - Launch

- (void)start
{
  if (self.completionHandler == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"Nobody would learn how this export ends"];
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
                     _(@"The melt command-line renderer could not be "
                       @"found.") }];
      return NO;
    }

  if (![self settingsMatchGraph])
    {
      if (error)
        *error = VEExportError(VEMediaEngineErrorBadSettings,
          _(@"The export settings do not match the film that was built for "
            @"them."));
      return NO;
    }

  NSString *dir =
    [NSTemporaryDirectory()
         stringByAppendingPathComponent:
             [NSString stringWithFormat: @"VideoEdit-export-%d-%@", getpid(),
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
                     _(@"The export working directory could not be "
                       @"created.") }];
      return NO;
    }
  [_stateLock lock];
  _workingDirectory = [dir copy];
  [_stateLock unlock];
  NSString *xmlPath = [dir stringByAppendingPathComponent: @"graph.xml"];
  NSString *finalXML = [self xmlStringWithWatermark];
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
                     _(@"The render graph could not be written.") }];
      return NO;
    }

  NSArray<NSString *> *consumerArguments =
    [self consumerArgumentsProbingWithMelt: meltPath
                                 directory: dir
                                     error: error];
  if (!consumerArguments)
    return NO;

  NSMutableArray<NSString *> *arguments =
    [NSMutableArray arrayWithObjects: xmlPath, @"-progress",
          @"-consumer",
          [NSString stringWithFormat: @"avformat:%@", _outputURL.path],
          nil];
  [arguments addObjectsFromArray: consumerArguments];
  [_stateLock lock];
  _meltArguments = [arguments copy];
  [_stateLock unlock];
  return [self runMelt: error];
}

/* Starts melt with the prepared arguments, and the thread that reads what
 * it says. */
- (BOOL)runMelt:(NSError **)error
{
  NSTask *task = [NSTask new];
  task.launchPath = [VEExportTask pathOfExecutable: @"melt"];
  task.arguments = _meltArguments;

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
  NSFileHandle *handles[2] =
    { stdoutPipe.fileHandleForReading, stderrPipe.fileHandleForReading };
  for (int i = 0; i < 2; i++)
    {
      [_pipeHandles[i] release];
      _pipeHandles[i] = [handles[i] retain];
      _pipeFDs[i] = [handles[i] fileDescriptor];
    }
  [_partialLines[0] release];
  [_partialLines[1] release];
  [_stderrTail release];
  _partialLines[0] = [NSMutableString new];
  _partialLines[1] = [NSMutableString new];
  _stderrTail = [NSMutableString new];
  _begun = NO;
  _hung = NO;
  if (_startedAt == nil)
    _startedAt = [[NSDate date] retain];
  [_stateLock unlock];

  @try
    {
      [task launchRegistered];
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
                                   _(@"The melt renderer could not be "
                                     @"launched: %@"),
                                   exception.reason ?: exception.name]
                 }];
      return NO;
    }

  [_stateLock lock];
  [_task release];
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
            {
              [_stateLock lock];
              _begun = YES;
              [_stateLock unlock];
              [self publishProgressFraction: percent.intValue / 100.0];
            }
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
  NSFileHandle *handles[2];
  NSMutableString *buffers[2];
  [_stateLock lock];
  handles[0] = [_pipeHandles[0] retain];
  handles[1] = [_pipeHandles[1] retain];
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
              /* Not close(): the handle would close the same number once
               * more when it goes, and by then it can be the number of a
               * file that somebody else has opened. */
              [handles[i] closeFile];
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
  [handles[0] release];
  [handles[1] release];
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

  [self removeFiles];

  NSError *error = info[@"error"];   /* nil on success */

  if (self.completionHandler)
    self.completionHandler(_outputURL, error);
}

/* The files the film is made of, as far as they are there. */
- (NSArray<NSString *> *)filesOfGraph
{
  NSRegularExpression *expression = [NSRegularExpression
    regularExpressionWithPattern:
      @"<property name=\"(?:warp_)?resource\">([^<]*)</property>"
    options: 0 error: NULL];
  NSMutableSet<NSString *> *files = [NSMutableSet set];
  for (NSTextCheckingResult *match in
         [expression matchesInString: _xmlString options: 0
                               range: NSMakeRange(0, [_xmlString length])])
    {
      NSString *path = [_xmlString substringWithRange: [match rangeAtIndex: 1]];
      NSDictionary *entities = @{ @"&lt;": @"<", @"&gt;": @">",
        @"&quot;": @"\"", @"&apos;": @"'" };
      for (NSString *entity in entities)
        path = [path stringByReplacingOccurrencesOfString: entity
                                               withString: entities[entity]];
      path = [path stringByReplacingOccurrencesOfString: @"&amp;"
                                             withString: @"&"];
      if ([path isAbsolutePath] && access([path fileSystemRepresentation],
                                          R_OK) == 0)
        [files addObject: path];
    }
  return [files allObjects];
}

/* Waits for melt. It writes black for a file it can no longer read and
 * says nothing, so this looks after the files, and stops it when one is
 * gone. Returns the names of those. It also ends a melt that stands still
 * before its first frame for longer than patience, unless that is 0. */
- (NSArray<NSString *> *)filesGoneBeforeMeltExits:(NSTimeInterval)patience
{
  VEStartWatch *watch = [[VEStartWatch alloc]
    initWithTask: _task file: _outputURL.path patience: patience];
  NSArray<NSString *> *files = [self filesOfGraph];
  NSMutableArray<NSString *> *gone = [NSMutableArray array];
  NSDate *next = [[NSDate date] retain];
  BOOL running = YES;
  while (running && [gone count] == 0 && !_hung)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      running = [_task isRunning];
      if (!running || [next timeIntervalSinceNow] <= 0.0)
        {
          for (NSString *path in files)
            if (access([path fileSystemRepresentation], R_OK) != 0)
              [gone addObject: [path lastPathComponent]];
          [next release];
          next = [[NSDate alloc] initWithTimeIntervalSinceNow: 1.0];
        }
      [_stateLock lock];
      BOOL begun = _begun;
      [_stateLock unlock];
      _hung = running && !begun && patience > 0.0 && [watch standsStill];
      if (running)
        [NSThread sleepForTimeInterval: 0.05];
      [pool release];
    }
  [next release];
  [watch release];
  if (_hung)
    kill([_task processIdentifier], SIGKILL);
  else if (running)
    [_task terminate];
  [_task waitUntilExit];
  return gone;
}

/* Waits for melt to exit and confirms the pipes drained; returns nil on
 * success, and also when melt was hanging. */
- (NSError *)errorAfterMeltExits:(NSTimeInterval)patience
{
  NSArray<NSString *> *gone = [self filesGoneBeforeMeltExits: patience];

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

  if ([gone count] > 0)
    return VEExportError(VEMediaEngineErrorMissingMedia,
      [NSString stringWithFormat: @"%@\n%@",
        _(@"The film cannot be exported because these files are missing "
          @"or cannot be read:"),
        [[gone sortedArrayUsingSelector: @selector(compare:)]
          componentsJoinedByString: @"\n"]]);
  if (_hung)
    return nil;
  if (exitCode != 0)
    return
      [NSError errorWithDomain: VEMediaEngineErrorDomain
                          code: VEMediaEngineErrorRenderFailed
                      userInfo:
            @{ NSLocalizedDescriptionKey:
                 [NSString stringWithFormat:
                               _(@"The exporter exited with status %d."),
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
                 _(@"The exporter reported success but produced no "
                   @"output file.") }];
  return nil;
}

/* Whether melt said that all is well and yet wrote no film. Its encoder
 * thread starts before melt notes that it is running; on a busy machine
 * the thread can look first, takes it that it was stopped, and closes a
 * film without a single picture (MLT 7.30, consumer_start). When melt notes
 * it only after that, it waits forever for the thread: then it was hanging. */
- (BOOL)wroteNothing
{
  NSDictionary *attributes = [[NSFileManager defaultManager]
    attributesOfItemAtPath: _outputURL.path error: NULL];
  if ([attributes fileSize] == 0)
    return YES;
  NSString *ffprobe = [VEToolLocator pathOfExecutable: @"ffprobe"];
  if (ffprobe == nil)
    return NO;
  NSTask *probe = [[NSTask new] autorelease];
  NSPipe *output = [NSPipe pipe];
  probe.launchPath = ffprobe;
  probe.arguments = @[ @"-v", @"quiet", @"-read_intervals", @"%+#1",
    @"-show_entries", @"packet=size", @"-of", @"csv=p=0", _outputURL.path ];
  probe.standardOutput = output;
  probe.standardError = [NSFileHandle fileHandleWithNullDevice];
  [probe launchRegistered];
  NSData *packets = [[output fileHandleForReading] readDataToEndOfFile];
  [probe waitUntilExit];
  return [packets length] == 0;
}

/* Runs melt until it has written something, or has failed. */
- (NSError *)errorAfterRuns
{
  for (int run = 0; run < kMostRuns; run++)
    {
      NSError *error = nil;
      if (run > 0 && ![self runMelt: &error])
        return error;
      error = [self errorAfterMeltExits:
                run + 1 < kMostRuns ? VEPatience * (1 << run) : 0.0];
      if (error != nil || [self isCancelled]
          || (!_hung && ![self wroteNothing]))
        return error;
    }
  return VEExportError(VEMediaEngineErrorRenderFailed,
    _(@"The exporter reported success but wrote no picture and no sound."));
}

/* Owns the whole export off the main thread so that every outcome, a
 * failed launch included, ends in exactly one completion report. */
- (void)supervisorThreadMain
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  NSError *launchError = nil;
  NSError *error = [self launchExport: &launchError]
    ? [self errorAfterRuns]
    : launchError;

  [_stateLock lock];
  BOOL wasCancelled = _cancelled;
  [_stateLock unlock];

  if (wasCancelled)
    error =
      [NSError errorWithDomain: VEMediaEngineErrorDomain
                          code: VEMediaEngineErrorCancelled
                      userInfo:
            @{ NSLocalizedDescriptionKey: _(@"The export was cancelled.") }];

  NSMutableDictionary *info = [NSMutableDictionary dictionary];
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
