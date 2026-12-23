/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECopyProbe.h"
#import "NSTask+VELaunch.h"
#import "VECopyPlan.h"
#import "VECopySource.h"
#import "VEToolLocator.h"
#include <unistd.h>

@implementation VEExportSettings (Copying)

- (VECopyRequest *)copyRequest
{
  VECopyRequest *request = [[VECopyRequest new] autorelease];
  request.width = self.width;
  request.height = self.height;
  request.fps = self.fps;
  request.codec = self.codec == VEExportCodecH264 ? @"h264"
    : self.codec == VEExportCodecH265 ? @"hevc" : nil;
  BOOL qualityOnly = self.purpose == VEExportPurposeBest
                     || self.purpose == VEExportPurposeScreen;
  request.bitsPerSecond = qualityOnly ? 0.0 : self.videoKbps * 1000.0;
  if (self.purpose == VEExportPurposeSound
      || self.purpose == VEExportPurposePicture)
    request.obstacle = @"the export is no film";
  else if (![@[ VEExportFormatMP4, VEExportFormatMOV, VEExportFormatMKV ]
              containsObject: self.format])
    request.obstacle =
      @"the film is asked for in a container that is not copied into";
  else if ([self.watermark length] > 0)
    request.obstacle = @"a watermark lies on every picture";
  return request;
}

@end

@implementation VECopyTool
{
  NSLock *_lock;
  NSTask *_task;
  BOOL _cancelled;
  NSString *_messages;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    _lock = [NSLock new];
  return self;
}

- (void)dealloc
{
  [_lock release];
  [_task release];
  [_messages release];
  [super dealloc];
}

- (BOOL)isCancelled
{
  [_lock lock];
  BOOL cancelled = _cancelled;
  [_lock unlock];
  return cancelled;
}

- (NSString *)messages
{
  [_lock lock];
  NSString *messages = [[_messages retain] autorelease];
  [_lock unlock];
  return messages;
}

- (void)setMessages:(NSString *)messages
{
  [_lock lock];
  [_messages autorelease];
  _messages = [messages copy];
  [_lock unlock];
}

- (void)cancel
{
  [_lock lock];
  _cancelled = YES;
  NSTask *task = [[_task retain] autorelease];
  [_lock unlock];
  if ([task isRunning])
    [task terminate];
}

- (NSData *)outputOfTool:(NSString *)name
               arguments:(NSArray<NSString *> *)arguments
{
  NSString *path = [VEToolLocator pathOfExecutable: name];
  if (path == nil)
    {
      [self setMessages: [NSString stringWithFormat: @"%@ was not found",
                                   name]];
      return nil;
    }
  /* What it complains about goes to a file: a pipe that nobody reads
   * while the output is read would stop the program when it is full. */
  NSString *complaints = [NSTemporaryDirectory()
    stringByAppendingPathComponent: [NSString stringWithFormat:
      @"VideoEdit-tool-%d-%@", (int)getpid(), [[NSUUID UUID] UUIDString]]];
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm createFileAtPath: complaints contents: nil attributes: nil];
  NSTask *task = [[NSTask new] autorelease];
  NSPipe *output = [NSPipe pipe];
  task.launchPath = path;
  task.arguments = arguments;
  task.standardInput = [NSFileHandle fileHandleWithNullDevice];
  task.standardOutput = output;
  task.standardError = [NSFileHandle fileHandleForWritingAtPath: complaints];

  [_lock lock];
  BOOL cancelled = _cancelled;
  if (!cancelled)
    {
      [_task release];
      _task = [task retain];
    }
  [_lock unlock];
  NSData *data = nil;
  if (!cancelled)
    {
      @try
        {
          [task launchRegistered];
          data = [[output fileHandleForReading] readDataToEndOfFile];
          [task waitUntilExit];
        }
      @catch (NSException *exception)
        {
          data = nil;
        }
    }
  NSString *said = [[[NSString alloc]
    initWithData: [NSData dataWithContentsOfFile: complaints]
        encoding: NSUTF8StringEncoding] autorelease];
  [fm removeItemAtPath: complaints error: NULL];
  [self setMessages: [NSString stringWithFormat: @"%@ %@: %@", name,
    [arguments componentsJoinedByString: @" "], said ?: @""]];
  if (data == nil || [self isCancelled] || [task terminationStatus] != 0)
    return nil;
  return data;
}

- (BOOL)runTool:(NSString *)name arguments:(NSArray<NSString *> *)arguments
{
  return [self outputOfTool: name arguments: arguments] != nil;
}

@end

@implementation VECopyProbe

+ (VECopySource *)readPieceAtPath:(NSString *)path
                    rateNumerator:(NSInteger)numerator
                  rateDenominator:(NSInteger)denominator
                             tool:(VECopyTool *)tool
{
  NSData *output = [tool outputOfTool: @"ffprobe" arguments: @[
    @"-v", @"error", @"-select_streams", @"v",
    @"-show_entries", [VECopySource probeEntries],
    @"-of", @"compact=nk=0:p=1", path ]];
  return [VECopySource pieceWithPath: path probeOutput:
    [[[NSString alloc] initWithData: output ?: [NSData data]
                           encoding: NSUTF8StringEncoding] autorelease]
    rateNumerator: numerator rateDenominator: denominator];
}

+ (VECopySource *)readPath:(NSString *)path tool:(VECopyTool *)tool
{
  tool = tool ?: [[VECopyTool new] autorelease];
  NSData *output = [tool outputOfTool: @"ffprobe" arguments: @[
    @"-v", @"error", @"-select_streams", @"v",
    @"-show_entries", [VECopySource probeEntries],
    @"-of", @"compact=nk=0:p=1", path ]];
  return [VECopySource sourceWithPath: path probeOutput:
    [[[NSString alloc] initWithData: output ?: [NSData data]
                           encoding: NSUTF8StringEncoding] autorelease]];
}

/* The first picture with all that stands before it, in Annex B form. */
+ (NSData *)beginningOfPath:(NSString *)path tool:(VECopyTool *)tool
{
  return [tool outputOfTool: @"ffmpeg" arguments: @[
    @"-v", @"error", @"-i", path, @"-map", @"0:v:0", @"-c", @"copy",
    @"-bsf:v", @"h264_mp4toannexb", @"-frames:v", @"1", @"-f", @"h264",
    @"pipe:1" ]];
}

static NSString *Hex(NSData *data)
{
  NSMutableString *text = [NSMutableString string];
  const unsigned char *bytes = [data bytes];
  for (NSUInteger i = 0; i < [data length]; i++)
    [text appendFormat: @"%02x", bytes[i]];
  return text;
}

+ (NSString *)parameterSetsOfPath:(NSString *)path tool:(VECopyTool *)tool
{
  tool = tool ?: [[VECopyTool new] autorelease];
  NSData *sets = [VECopySource parameterSetsInAnnexB:
    [self beginningOfPath: path tool: tool]];
  return sets == nil ? nil : Hex(sets);
}

/* How our encoder has to be set to go on where the file's left off. What
 * the stream says about its colours is in its parameter sets, and the
 * encoder takes it from the pictures it is given: so the pictures are
 * told, whatever they said before. */
+ (NSArray<NSString *> *)encoderArgumentsForSource:(VECopySource *)source
                                        parameters:(NSString *)parameters
                                           colours:(NSArray<NSString *> *)colours
{
  return @[
    @"-vf", [NSString stringWithFormat: @"setsar=%d,setparams=range=%@"
      @":color_primaries=%@:color_trc=%@:colorspace=%@",
      source.saysPixelsAreSquare ? 1 : 0, colours[0], colours[1], colours[2],
      colours[3]],
    @"-c:v", @"libx264", @"-pix_fmt", @"yuv420p",
    @"-x264-params", parameters ];
}

+ (BOOL)encoderArgumentsSetQuality:(NSArray<NSString *> *)arguments
{
  NSUInteger index = [arguments indexOfObject: @"-x264-params"];
  if (index == NSNotFound || index + 1 >= [arguments count])
    return NO;
  NSString *parameters = arguments[index + 1];
  return [parameters rangeOfString: @"crf="].location != NSNotFound
         || [parameters rangeOfString: @":qp="].location != NSNotFound;
}

+ (void)tryEncoderForSource:(VECopySource *)source tool:(VECopyTool *)tool
{
  NSData *beginning = [self beginningOfPath: source.path tool: tool];
  NSData *sets = [VECopySource parameterSetsInAnnexB: beginning];
  if (sets == nil)
    return;
  source.parameterSetsID = Hex(sets);
  NSString *parameters = [VECopySource x264ParametersForOptions:
    [VECopySource x264OptionsInAnnexB: beginning] level: source.level];
  if (parameters == nil)
    return;
  /* A container can name colours that the stream itself leaves open, so
   * each of the four is tried as the file says and as not said: range,
   * primaries, transfer, matrix. The likeliest come first. */
  NSArray<NSString *> *said = @[ source.colorRange, source.colorPrimaries,
                                 source.colorTransfer, source.colorSpace ];
  static const int order[] = { 15, 9, 0, 8, 1, 13, 11, 14, 7, 12, 3, 5, 10,
                               6, 4, 2 };
  NSMutableArray<NSArray *> *tried = [NSMutableArray array];
  for (size_t i = 0; i < sizeof(order) / sizeof(order[0]); i++)
    {
      NSMutableArray<NSString *> *colours = [NSMutableArray array];
      for (int c = 0; c < 4; c++)
        [colours addObject: (order[i] & (8 >> c)) ? said[c] : @"unknown"];
      if ([tried containsObject: colours] || [tool isCancelled])
        continue;
      [tried addObject: colours];
      NSArray<NSString *> *encoder =
        [self encoderArgumentsForSource: source parameters: parameters
                                colours: colours];
      NSMutableArray<NSString *> *arguments =
        [NSMutableArray arrayWithArray: @[
          @"-v", @"error", @"-f", @"lavfi", @"-i",
          [NSString stringWithFormat: @"color=black:s=%ldx%ld:r=%ld/%ld",
            (long)source.width, (long)source.height,
            (long)source.rateNumerator, (long)source.rateDenominator],
          @"-frames:v", @"3" ]];
      [arguments addObjectsFromArray: encoder];
      if (![VECopyProbe encoderArgumentsSetQuality: encoder])
        [arguments addObjectsFromArray: @[ @"-b:v", @"1000k" ]];
      [arguments addObjectsFromArray: @[ @"-f", @"h264", @"pipe:1" ]];
      NSData *ours = [VECopySource parameterSetsInAnnexB:
        [tool outputOfTool: @"ffmpeg" arguments: arguments]];
      if ([ours isEqualToData: sets])
        {
          source.continuingEncoderArguments = encoder;
          return;
        }
    }
}

static NSMutableDictionary<NSString *, VECopySource *> *known = nil;
static NSLock *knownLock = nil;

+ (void)initialize
{
  if (self == [VECopyProbe class])
    {
      known = [NSMutableDictionary new];
      knownLock = [NSLock new];
    }
}

static NSString *KeyOfPath(NSString *path)
{
  NSDictionary *attributes = [[NSFileManager defaultManager]
    attributesOfItemAtPath: path error: NULL];
  return [NSString stringWithFormat: @"%@|%llu|%f", path,
    [attributes fileSize],
    [[attributes fileModificationDate] timeIntervalSinceReferenceDate]];
}

/* One pass over the packets of the file, nothing is decoded: the times of
 * the pictures that are IDR pictures, and all parameter sets there are. */
+ (void)confirmKeyPicturesOfSource:(VECopySource *)source
                              tool:(VECopyTool *)tool
{
  BOOL hevc = [source.codec isEqualToString: @"hevc"];
  if (!hevc && ![source.codec isEqualToString: @"h264"])
    return;
  NSString *setsPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-sets-%@",
      [[NSProcessInfo processInfo] globallyUniqueString]]];
  NSString *first = hevc ? @"hevc_mp4toannexb" : @"h264_mp4toannexb";
  NSData *listed = [tool outputOfTool: @"ffmpeg" arguments: @[
    @"-v", @"error", @"-y", @"-copyts", @"-i", source.path,
    @"-map", @"0:v:0", @"-c", @"copy", @"-bsf:v",
    [first stringByAppendingString: hevc
      ? @",filter_units=pass_types=19|20" : @",filter_units=pass_types=5"],
    @"-f", @"framecrc", @"pipe:1",
    @"-map", @"0:v:0", @"-c", @"copy", @"-bsf:v",
    [first stringByAppendingString: hevc
      ? @",filter_units=pass_types=32|33|34"
      : @",filter_units=pass_types=7|8"],
    @"-f", hevc ? @"hevc" : @"h264", setsPath ]];
  NSData *sets = [NSData dataWithContentsOfFile: setsPath];
  [[NSFileManager defaultManager] removeItemAtPath: setsPath error: NULL];
  NSString *text = listed == nil ? nil
    : [[[NSString alloc] initWithData: listed
                             encoding: NSUTF8StringEncoding] autorelease];
  double unit = 0.0;
  NSMutableArray<NSNumber *> *times = [NSMutableArray array];
  for (NSString *line in [text componentsSeparatedByString: @"\n"])
    {
      if ([line hasPrefix: @"#tb 0:"])
        {
          NSArray<NSString *> *parts = [[[line substringFromIndex: 6]
            stringByTrimmingCharactersInSet:
              [NSCharacterSet whitespaceCharacterSet]]
            componentsSeparatedByString: @"/"];
          if ([parts count] == 2 && [parts[1] doubleValue] > 0.0)
            unit = [parts[0] doubleValue] / [parts[1] doubleValue];
        }
      else if (![line hasPrefix: @"#"])
        {
          NSArray<NSString *> *fields =
            [line componentsSeparatedByString: @","];
          if ([fields count] >= 3)
            [times addObject: @([fields[2] doubleValue] * unit)];
        }
    }
  if (text == nil || unit <= 0.0 || sets == nil)
    [source refuse: @"its key pictures cannot be told from others"];
  else if (![VECopySource hasOneParameterSetOfEachKindInAnnexB: sets
                                                         codec: source.codec])
    [source refuse: @"its parameter sets change on the way, or there are "
                    @"several of a kind"];
  else
    [source confirmKeyPicturesAtTimes: times];
}

+ (VECopySource *)knownSourceForPath:(NSString *)path
{
  NSString *key = KeyOfPath(path);
  [knownLock lock];
  VECopySource *source = [[known[key] retain] autorelease];
  [knownLock unlock];
  return source;
}

+ (VECopySource *)sourceForPath:(NSString *)path tool:(VECopyTool *)tool
{
  NSString *key = KeyOfPath(path);
  VECopySource *source = [self knownSourceForPath: path];
  if (source != nil)
    return source;

  tool = tool ?: [[VECopyTool new] autorelease];
  source = [self readPath: path tool: tool];
  if (source.reasonAgainstCopying == nil)
    [self confirmKeyPicturesOfSource: source tool: tool];
  if (source.reasonAgainstCopying == nil
      && [source.codec isEqualToString: @"h264"])
    [self tryEncoderForSource: source tool: tool];
  if (![tool isCancelled])
    {
      [knownLock lock];
      known[key] = source;
      [knownLock unlock];
    }
  return source;
}

@end
