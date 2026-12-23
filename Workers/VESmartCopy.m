/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESmartCopy.h"
#import "VECopyPlan.h"
#import "VECopyProbe.h"
#import "VECopySource.h"
#import "VEExportTask.h"
#import "VEMediaEngine.h"

NSString * const VESmartCopyErrorDomain = @"VESmartCopyErrorDomain";

/* How much there is to do, in the time that rendering one frame takes. */
static const double kCostOfEncoding = 0.6;
static const double kCostOfSound = 0.03;
static const double kCostOfCopying = 0.004;
static const double kCostOfJoining = 0.004;
static const double kCostOfSeam = 4.0;

@implementation VESmartCopy
{
  VECopyPlan *_plan;
  NSString *_xmlString;
  NSString *_path;
  NSDictionary *_settings;
  NSString *_folder;
  long long _rateNumerator;
  long long _rateDenominator;

  VECopyTool *_tool;
  NSLock *_lock;
  VEExportTask *_soundTask;
  VEExportTask *_pictureTask;
  /* 0 while it runs, 1 done, -1 failed. */
  int _soundState;
  int _pictureState;
  NSError *_taskError;
  BOOL _cancelled;
  BOOL _started;

  double _soundProgress;
  double _pictureProgress;
  double _stepsDone;
  NSError *_error;
}

static BOOL spoilsNext = NO;

+ (void)spoilNextFilm
{
  spoilsNext = YES;
}

+ (BOOL)mixesEncoders
{
  return [[NSUserDefaults standardUserDefaults]
           boolForKey: @"SmartCopyMixesEncoders"];
}

- (instancetype)initWithPlan:(VECopyPlan *)plan
                   xmlString:(NSString *)xmlString
                        path:(NSString *)path
                    settings:(NSDictionary *)settings
{
  self = [super init];
  if (self != nil)
    {
      _plan = [plan retain];
      /* The graph's files outlive the runs of melt that are made here. */
      NSString *files = [NSString stringWithFormat:
        @"<property name=\"%@\">[^<]*</property>",
        [NSRegularExpression escapedPatternForString: VEGraphFilesProperty]];
      _xmlString = [[xmlString stringByReplacingOccurrencesOfString: files
        withString: @"" options: NSRegularExpressionSearch
        range: NSMakeRange(0, [xmlString length])] copy];
      _path = [path copy];
      _settings = [settings copy];
      _folder = [[path stringByAppendingString: @".parts"] copy];
      _tool = [VECopyTool new];
      _lock = [NSLock new];
    }
  return self;
}

- (void)dealloc
{
  [_plan release];
  [_xmlString release];
  [_path release];
  [_settings release];
  [_folder release];
  [_tool release];
  [_lock release];
  [_soundTask release];
  [_pictureTask release];
  [_taskError release];
  [_error release];
  [_progressHandler release];
  [_completionHandler release];
  [super dealloc];
}

#pragma mark - The graph

+ (NSString *)xmlString:(NSString *)xmlString
          playingRanges:(NSArray<NSDictionary *> *)ranges
{
  /* What melt plays is named at the top, or is the last thing in the
   * file. */
  NSRegularExpression *top = [NSRegularExpression
    regularExpressionWithPattern: @"<mlt\\b[^>]*?\\sproducer=\"([^\"]+)\""
                         options: 0 error: NULL];
  NSTextCheckingResult *named = [top firstMatchInString: xmlString options: 0
    range: NSMakeRange(0, [xmlString length])];
  NSString *film = nil;
  if (named != nil)
    film = [xmlString substringWithRange: [named rangeAtIndex: 1]];
  else
    {
      NSRegularExpression *last = [NSRegularExpression
        regularExpressionWithPattern:
          @"<(?:tractor|playlist|producer|chain)\\b[^>]*?\\sid=\"([^\"]+)\""
          options: 0 error: NULL];
      NSTextCheckingResult *found = [[last matchesInString: xmlString
        options: 0 range: NSMakeRange(0, [xmlString length])] lastObject];
      /* The last element that stands by itself is the last tractor. */
      NSRange tractor = [xmlString rangeOfString: @"<tractor"
                                         options: NSBackwardsSearch];
      if (tractor.location != NSNotFound)
        {
          NSRegularExpression *identifier = [NSRegularExpression
            regularExpressionWithPattern: @"<tractor\\b[^>]*?\\sid=\"([^\"]+)\""
            options: 0 error: NULL];
          found = [identifier firstMatchInString: xmlString options: 0
            range: NSMakeRange(tractor.location,
                               [xmlString length] - tractor.location)];
        }
      if (found != nil)
        film = [xmlString substringWithRange: [found rangeAtIndex: 1]];
    }
  NSRange end = [xmlString rangeOfString: @"</mlt>" options: NSBackwardsSearch];
  if (film == nil || end.location == NSNotFound)
    return nil;

  NSMutableString *list = [NSMutableString stringWithString:
    @"<playlist id=\"vesmartcopy\">\n"];
  for (NSDictionary *range in ranges)
    {
      long first = [range[@"first"] longValue];
      [list appendFormat: @"<entry producer=\"%@\" in=\"%ld\" out=\"%ld\"/>\n",
            film, first, first + [range[@"count"] longValue] - 1];
    }
  [list appendString: @"</playlist>\n"];
  NSMutableString *wrapped = [[xmlString mutableCopy] autorelease];
  [wrapped insertString: list atIndex: end.location];
  if (named != nil)
    [wrapped replaceCharactersInRange: [named rangeAtIndex: 1]
                           withString: @"vesmartcopy"];
  return wrapped;
}

#pragma mark - State

- (BOOL)isCancelled
{
  [_lock lock];
  BOOL cancelled = _cancelled;
  [_lock unlock];
  return cancelled;
}

- (void)cancel
{
  [_lock lock];
  _cancelled = YES;
  VEExportTask *sound = [[_soundTask retain] autorelease];
  VEExportTask *picture = [[_pictureTask retain] autorelease];
  [_lock unlock];
  [_tool cancel];
  [sound cancel];
  [picture cancel];
}

- (double)workOfSeams
{
  return kCostOfSeam * (double)([_plan.stretches count] + 1);
}

- (double)allWork
{
  return _plan.encodedFrames * (1.0 + kCostOfEncoding)
         + _plan.frameCount * (kCostOfSound + kCostOfJoining)
         + _plan.copiedFrames * kCostOfCopying + [self workOfSeams];
}

- (void)tellProgress
{
  [_lock lock];
  double done = _pictureProgress * _plan.encodedFrames
                + _soundProgress * _plan.frameCount * kCostOfSound
                + _stepsDone;
  [_lock unlock];
  double fraction = MIN(1.0, done / MAX(1.0, [self allWork]));
  if (_progressHandler != nil)
    _progressHandler(fraction);
}

- (void)didWork:(double)work
{
  [_lock lock];
  _stepsDone += work;
  [_lock unlock];
  [self performSelectorOnMainThread: @selector(tellProgress) withObject: nil
                      waitUntilDone: NO];
}

- (BOOL)failWith:(NSString *)format, ...
{
  va_list arguments;
  va_start(arguments, format);
  NSString *message = [[[NSString alloc] initWithFormat: format
                                              arguments: arguments] autorelease];
  va_end(arguments);
  if (_error == nil)
    _error = [[NSError errorWithDomain: VESmartCopyErrorDomain code: 1
      userInfo: @{ NSLocalizedDescriptionKey: message }] retain];
  return NO;
}

#pragma mark - melt

- (NSDictionary *)settingsWith:(NSDictionary *)more
{
  NSMutableDictionary *settings = [NSMutableDictionary dictionary];
  for (NSString *key in @[ VEExportWidthKey, VEExportHeightKey,
                           VEExportFPSKey ])
    if (_settings[key] != nil)
      settings[key] = _settings[key];
  [settings addEntriesFromDictionary: more];
  return settings;
}

- (NSString *)soundPath
{
  BOOL matroska = [_settings[VEExportFormatKey] isEqualToString: @"matroska"];
  return [_folder stringByAppendingPathComponent:
    matroska ? @"sound.mka" : @"sound.mp4"];
}

- (NSString *)renderedPath
{
  return [_folder stringByAppendingPathComponent: @"rendered.mkv"];
}

- (NSArray<NSDictionary *> *)encodedRanges
{
  NSMutableArray *ranges = [NSMutableArray array];
  for (VECopyStretch *stretch in _plan.stretches)
    if (![stretch isCopied])
      [ranges addObject: @{ @"first": @(stretch.firstFrame),
                            @"count": @(stretch.frameCount) }];
  return ranges;
}

/* On the main thread: both runs of melt begin. */
- (void)startTasks
{
  __block VESmartCopy *copy = self;
  BOOL matroska = [_settings[VEExportFormatKey] isEqualToString: @"matroska"];
  NSMutableDictionary *sound = [NSMutableDictionary dictionaryWithDictionary: @{
    VEExportAudioOnlyKey: @YES,
    VEExportFormatKey: matroska ? @"matroska" : @"mp4",
    /* Or melt renders every picture only to throw it away. */
    VEExportConsumerArgumentsKey: @[ @"video_off=1" ] }];
  for (NSString *key in @[ VEExportAudioCodecKey, VEExportAudioBitrateKey ])
    if (_settings[key] != nil)
      sound[key] = _settings[key];
  [_lock lock];
  _soundTask = [[VEExportTask alloc]
    initWithXMLString: _xmlString
            outputURL: [NSURL fileURLWithPath: [self soundPath]]
             settings: [self settingsWith: sound]];
  [_lock unlock];
  _soundTask.progressHandler = ^(double fraction, double elapsed) {
    (void)elapsed;
    [copy->_lock lock];
    copy->_soundProgress = fraction;
    [copy->_lock unlock];
    [copy tellProgress];
  };
  _soundTask.completionHandler = ^(NSURL *url, NSError *error) {
    (void)url;
    [copy taskEnded: &copy->_soundState progress: &copy->_soundProgress
              error: error];
  };

  NSArray *ranges = [self encodedRanges];
  if ([ranges count] > 0)
    {
      /* Without loss, so that the encoder that follows is the only one
       * these frames go through, as in the slow export. */
      NSString *graph = [VESmartCopy xmlString: _xmlString
                                 playingRanges: ranges];
      [_lock lock];
      _pictureTask = graph == nil ? nil : [[VEExportTask alloc]
        initWithXMLString: graph
                outputURL: [NSURL fileURLWithPath: [self renderedPath]]
                 settings: [self settingsWith: @{
          VEExportFormatKey: @"matroska",
          VEExportVideoCodecKey: @"libx264",
          VEExportConsumerArgumentsKey: @[ @"qp=0", @"preset=ultrafast",
            @"pix_fmt=yuv420p", @"an=1" ] }]];
      [_lock unlock];
      if (_pictureTask == nil)
        {
          [_lock lock];
          _pictureState = -1;
          [_lock unlock];
        }
      _pictureTask.progressHandler = ^(double fraction, double elapsed) {
        (void)elapsed;
        [copy->_lock lock];
        copy->_pictureProgress = fraction;
        [copy->_lock unlock];
        [copy tellProgress];
      };
      _pictureTask.completionHandler = ^(NSURL *url, NSError *error) {
        (void)url;
        [copy taskEnded: &copy->_pictureState
               progress: &copy->_pictureProgress error: error];
      };
    }
  else
    _pictureState = 1;
  [_soundTask start];
  [_pictureTask start];
}

- (void)taskEnded:(int *)state progress:(double *)progress error:(NSError *)error
{
  [_lock lock];
  *state = error == nil ? 1 : -1;
  if (error == nil)
    *progress = 1.0;
  else if (_taskError == nil)
    _taskError = [error retain];
  [_lock unlock];
  [self tellProgress];
}

/* Waits for melt; NO when a run failed or all was cancelled. */
- (BOOL)waitForTasks
{
  for (;;)
    {
      [_lock lock];
      int sound = _soundState, picture = _pictureState;
      NSError *error = [[_taskError retain] autorelease];
      [_lock unlock];
      if (sound < 0 || picture < 0)
        {
          /* The other one is of no use any more. */
          [_soundTask cancel];
          [_pictureTask cancel];
          while (![self tasksAreOver])
            [NSThread sleepForTimeInterval: 0.02];
          return [self failWith: @"melt: %@", [error localizedDescription]];
        }
      if (sound > 0 && picture > 0)
        return YES;
      [NSThread sleepForTimeInterval: 0.02];
    }
}

- (BOOL)tasksAreOver
{
  [_lock lock];
  BOOL over = _soundState != 0 && _pictureState != 0;
  [_lock unlock];
  return over;
}

#pragma mark - The parts

- (NSString *)partPathOfStretch:(NSUInteger)index
{
  return [_folder stringByAppendingPathComponent:
    [NSString stringWithFormat: @"part-%04lu.ts", (unsigned long)index]];
}

- (double)secondsOfFrames:(NSInteger)frames
{
  return (double)frames * _rateDenominator / _rateNumerator;
}

/* Whether a part has its pictures, evenly spaced; and how far it reorders
 * them. */
- (BOOL)checkPart:(NSString *)path frames:(NSInteger)frames
            depth:(NSInteger *)depth
{
  VECopySource *part = [VECopyProbe readPieceAtPath: path
    rateNumerator: _rateNumerator rateDenominator: _rateDenominator
    tool: _tool];
  if (part.reasonAgainstCopying != nil || part.frameCount != frames
      || ![part canBeginAtFrame: 0])
    return [self failWith: @"%@ should have %ld pictures and has %ld (%@)",
                 [path lastPathComponent], (long)frames,
                 (long)part.frameCount, part.reasonAgainstCopying];
  *depth = MAX(*depth, part.reorderDepth);
  return YES;
}

- (BOOL)copyStretch:(VECopyStretch *)stretch to:(NSString *)path
              depth:(NSInteger *)depth
{
  VECopySource *source = stretch.source;
  if (![source canBeginAtFrame: stretch.sourceFrame]
      || ![source canEndBeforeFrame: stretch.sourceFrame + stretch.frameCount])
    return [self failWith: @"The plan copies from where no copy can begin"];
  /* From the key picture on: a demuxer finds the last one at or before a
   * time, and what it gives before that time is left out. Half a frame
   * earlier, since times are rounded. */
  double time = [source timeOfFrame: stretch.sourceFrame]
                - [self secondsOfFrames: 1] / 2.0;
  BOOL hevc = [source.codec isEqualToString: @"hevc"];
  if (![_tool runTool: @"ffmpeg" arguments: @[
          @"-v", @"error", @"-y", @"-seek_timestamp", @"1",
          @"-ss", [NSString stringWithFormat: @"%.6f", time],
          @"-i", source.path, @"-map", @"0:v:0", @"-c", @"copy",
          @"-copypriorss", @"0",
          @"-frames:v", [NSString stringWithFormat: @"%ld",
                                  (long)stretch.frameCount],
          @"-bsf:v", hevc ? @"hevc_mp4toannexb" : @"h264_mp4toannexb",
          @"-pat_period", @"0.01", @"-sdt_period", @"0.01",
          @"-f", @"mpegts", path ]])
    return [self failWith: @"Copying failed: %@", [_tool messages]];
  return [self checkPart: path frames: stretch.frameCount depth: depth];
}

/* A piece of a few small pictures is a transport stream that nothing can
 * read unless it says often what is in it; hence the tables every
 * hundredth of a second, here and where pieces are copied.
 *
 * All rendered frames are encoded in one run, with a key picture at the
 * first frame of every stretch, and divided there. */
- (BOOL)encodeStretches:(NSArray<NSNumber *> *)indexes depth:(NSInteger *)depth
{
  NSMutableArray<NSString *> *keys = [NSMutableArray array];
  NSMutableArray<NSString *> *splits = [NSMutableArray array];
  NSInteger frame = 0;
  for (NSNumber *index in indexes)
    {
      [keys addObject: [NSString stringWithFormat: @"eq(n,%ld)", (long)frame]];
      if (frame > 0)
        [splits addObject: [NSString stringWithFormat: @"%ld", (long)frame]];
      frame += _plan.stretches[[index unsignedIntegerValue]].frameCount;
    }
  NSMutableArray<NSString *> *arguments = [NSMutableArray arrayWithArray: @[
    @"-v", @"error", @"-y", @"-i", [self renderedPath], @"-an" ]];
  NSArray<NSString *> *continuing = _plan.encoderArguments;
  double kbps = [_settings[VEExportVideoBitrateKey] doubleValue];
  NSString *rate = [NSString stringWithFormat: @"%.0fk", MAX(kbps, 150.0)];
  NSString *peak = [NSString stringWithFormat: @"%.0fk",
                             2.0 * MAX(kbps, 150.0)];
  if (continuing != nil)
    {
      [arguments addObjectsFromArray: continuing];
      if (![VECopyProbe encoderArgumentsSetQuality: continuing])
        [arguments addObjectsFromArray: @[ @"-b:v", rate ]];
    }
  else
    [arguments addObjectsFromArray: @[
      @"-c:v", @"libx264", @"-pix_fmt", @"yuv420p", @"-b:v", rate,
      @"-maxrate", peak, @"-bufsize", peak ]];
  if (_settings[VEExportGOPKey] != nil)
    [arguments addObjectsFromArray: @[
      @"-g", [_settings[VEExportGOPKey] stringValue] ]];
  [arguments addObjectsFromArray: @[
    @"-force_key_frames",
    [@"expr:" stringByAppendingString: [keys componentsJoinedByString: @"+"]],
    @"-forced-idr", @"1" ]];
  NSString *pattern = [_folder stringByAppendingPathComponent:
                                 @"encoded-%04d.ts"];
  if ([splits count] > 0)
    [arguments addObjectsFromArray: @[
      @"-f", @"segment", @"-segment_format", @"mpegts",
      @"-segment_format_options", @"pat_period=0.01:sdt_period=0.01",
      @"-segment_frames", [splits componentsJoinedByString: @","],
      @"-reset_timestamps", @"1", pattern ]];
  else
    [arguments addObjectsFromArray: @[
      @"-pat_period", @"0.01", @"-sdt_period", @"0.01",
      @"-f", @"mpegts", [NSString stringWithFormat: pattern, 0] ]];
  if (![_tool runTool: @"ffmpeg" arguments: arguments])
    return [self failWith: @"Encoding failed: %@", [_tool messages]];

  NSFileManager *fm = [NSFileManager defaultManager];
  for (NSUInteger i = 0; i < [indexes count]; i++)
    {
      NSUInteger index = [indexes[i] unsignedIntegerValue];
      NSString *part = [self partPathOfStretch: index];
      if (![fm moveItemAtPath: [NSString stringWithFormat: pattern, (int)i]
                       toPath: part error: NULL]
          || ![self checkPart: part
                       frames: _plan.stretches[index].frameCount
                        depth: depth])
        return [self failWith: @"A stretch was not encoded"];
    }
  return YES;
}

/* The encoder promised the parameter sets of the files it continues. */
- (BOOL)checkParameterSets
{
  NSString *copied = nil, *encoded = nil;
  for (NSUInteger i = 0; i < [_plan.stretches count]; i++)
    {
      VECopyStretch *stretch = _plan.stretches[i];
      if ([stretch isCopied] && copied == nil)
        copied = stretch.source.parameterSetsID;
      else if (![stretch isCopied] && encoded == nil)
        encoded = [VECopyProbe parameterSetsOfPath:
                                 [self partPathOfStretch: i] tool: _tool];
    }
  if (copied == nil || ![copied isEqualToString: encoded ?: @""])
    return [self failWith: @"The encoder wrote other parameter sets (%@) "
                 @"than the file has (%@)", encoded, copied];
  return YES;
}

#pragma mark - The film

- (BOOL)joinWithDepth:(NSInteger)depth
{
  NSMutableString *list = [NSMutableString stringWithString:
                            @"ffconcat version 1.0\n"];
  NSUInteger count = [_plan.stretches count];
  BOOL spoils = spoilsNext;
  spoilsNext = NO;
  for (NSUInteger n = 0; n < count; n++)
    {
      NSUInteger i = spoils ? count - 1 - n : n;
      [list appendFormat: @"file '%@'\nduration %.9f\n",
            [[self partPathOfStretch: i] lastPathComponent],
            [self secondsOfFrames: _plan.stretches[i].frameCount]];
    }
  NSString *listPath = [_folder stringByAppendingPathComponent: @"parts.txt"];
  if (![list writeToFile: listPath atomically: NO
                encoding: NSUTF8StringEncoding error: NULL])
    return [self failWith: @"The list of parts could not be written"];

  BOOL hevc = [_plan.codec isEqualToString: @"hevc"];
  NSString *container = _settings[VEExportFormatKey] ?: @"mp4";
  BOOL isMP4 = [@[ @"mp4", @"mov" ] containsObject: container];
  /* Every picture at the time of its place, counted in frames, and decoded
   * in the order of the packets, as early as the pictures that are shown
   * after later ones need it. */
  NSString *times = [NSString stringWithFormat:
    @"setts=time_base=%lld/%lld:duration=1:dts=N-%ld"
    @":pts=round((PTS-STARTPTS)*TB*%lld/%lld)",
    _rateDenominator, _rateNumerator, (long)depth,
    _rateNumerator, _rateDenominator];
  /* With one set of parameters for all, the copies in the stream, and the
   * marks between pictures that a transport stream needs, are left out. */
  NSString *filters = _plan.needsParameterSetsInStream ? times
    : [NSString stringWithFormat: @"filter_units=remove_types=%@,%@",
                hevc ? @"32|33|34|35" : @"7|8|9", times];
  NSMutableArray<NSString *> *arguments = [NSMutableArray arrayWithArray: @[
    @"-v", @"error", @"-y", @"-f", @"concat", @"-safe", @"0",
    @"-i", listPath, @"-i", [self soundPath],
    @"-map", @"0:v:0", @"-map", @"1:a:0", @"-c", @"copy",
    @"-bsf:v", filters,
    /* The colours of the film, which the plan demands of every file that
     * names its own; one that names none is read with these, and the film
     * says so for it. */
    @"-color_primaries", @"bt709", @"-color_trc", @"bt709",
    @"-colorspace", @"bt709", @"-color_range", @"tv" ]];
  if (isMP4)
    [arguments addObjectsFromArray: @[
      @"-tag:v", hevc ? @"hvc1"
        : _plan.needsParameterSetsInStream ? @"avc3" : @"avc1",
      @"-movflags", @"+faststart" ]];
  [arguments addObjectsFromArray: @[ @"-f", container, _path ]];
  if (![_tool runTool: @"ffmpeg" arguments: arguments])
    return [self failWith: @"Joining failed: %@", [_tool messages]];
  return YES;
}

/* The checksum of one decoded picture at a time of a file. */
/* The first picture at or after a time, exactly: the file is decoded
 * from the last key picture that its index knows before it. Not every key
 * picture of a Matroska file is in its index, so a jump that only goes to
 * the key picture can end far before it. */
- (NSString *)pictureOf:(NSString *)path atTime:(double)time
{
  NSData *output = [_tool outputOfTool: @"ffmpeg" arguments: @[
    @"-v", @"error", @"-xerror", @"-err_detect", @"explode",
    @"-seek_timestamp", @"1",
    @"-ss", [NSString stringWithFormat: @"%.6f", time], @"-i", path,
    @"-an", @"-map", @"0:v:0", @"-frames:v", @"1", @"-f", @"md5", @"pipe:1" ]];
  NSString *text = [[[NSString alloc] initWithData: output ?: [NSData data]
    encoding: NSUTF8StringEncoding] autorelease];
  return [text hasPrefix: @"MD5="] && [[_tool messages] hasSuffix: @": "]
    ? [text stringByTrimmingCharactersInSet:
              [NSCharacterSet whitespaceAndNewlineCharacterSet]] : nil;
}

- (BOOL)verify
{
  VECopySource *film = [VECopyProbe readPieceAtPath: _path
    rateNumerator: _rateNumerator rateDenominator: _rateDenominator
    tool: _tool];
  if (film.reasonAgainstCopying != nil
      || film.frameCount != _plan.frameCount || ![film canBeginAtFrame: 0])
    return [self failWith: @"The film should have %ld pictures and has %ld "
                 @"(%@)", (long)_plan.frameCount, (long)film.frameCount,
                 film.reasonAgainstCopying];
  /* A quarter of a frame after a key picture: jumping there finds it. */
  double quarter = [self secondsOfFrames: 1] / 4.0;
  for (VECopyStretch *stretch in _plan.stretches)
    {
      if ([self isCancelled])
        return NO;
      /* From the key picture before the seam over it, and on until the
       * pictures after it have come out in their order; any picture that
       * cannot be decoded as it was encoded ends it. What lies further
       * inside a stretch was decodable where it came from. */
      NSInteger from = MAX((NSInteger)0, stretch.firstFrame - 1);
      while (from > 0 && ![film canBeginAtFrame: from])
        from--;
      double seam = [film timeOfFrame: stretch.firstFrame];
      NSInteger frames = stretch.firstFrame - from
        + MIN(stretch.frameCount, 2 * film.reorderDepth + 4);
      NSData *decoded = [_tool outputOfTool: @"ffmpeg" arguments: @[
        @"-v", @"error", @"-xerror", @"-err_detect", @"explode",
        @"-seek_timestamp", @"1", @"-noaccurate_seek",
        @"-ss", [NSString stringWithFormat: @"%.6f",
                 [film timeOfFrame: from] + quarter],
        @"-i", _path, @"-an", @"-map", @"0:v:0",
        @"-frames:v", [NSString stringWithFormat: @"%ld", (long)frames],
        @"-f", @"null", @"-" ]];
      if (decoded == nil || ![[_tool messages] hasSuffix: @": "])
        return [self failWith: @"The film is not decoded cleanly around "
                     @"frame %ld: %@", (long)stretch.firstFrame,
                     [_tool messages]];
      if ([stretch isCopied])
        {
          /* The second picture of the stretch, which is decoded from its
           * first; the first itself needs the stretch before. */
          double step = stretch.frameCount > 1 ? quarter : -quarter;
          NSString *ours = [self pictureOf: _path atTime: seam + step];
          NSString *theirs = [self pictureOf: stretch.source.path atTime:
            [stretch.source timeOfFrame: stretch.sourceFrame] + step];
          if (ours == nil || ![ours isEqualToString: theirs ?: @""])
            return [self failWith: @"Frame %ld of the film is not picture "
                         @"%ld of %@", (long)stretch.firstFrame,
                         (long)stretch.sourceFrame, stretch.source.path];
        }
      [self didWork: kCostOfSeam];
    }
  return YES;
}

- (BOOL)make
{
  NSFileManager *fm = [NSFileManager defaultManager];
  if (![fm createDirectoryAtPath: _folder withIntermediateDirectories: YES
                      attributes: nil error: NULL])
    return [self failWith: @"No folder for the parts"];
  [self performSelectorOnMainThread: @selector(startTasks) withObject: nil
                      waitUntilDone: YES];

  /* While melt renders, the copies are made. */
  NSInteger depth = 0;
  NSDate *begin = [NSDate date];
  double copied = 0.0, rendered = 0.0, encodedAt = 0.0, joined = 0.0;
  NSMutableArray<NSNumber *> *encoded = [NSMutableArray array];
  for (NSUInteger i = 0; i < [_plan.stretches count]; i++)
    {
      VECopyStretch *stretch = _plan.stretches[i];
      if (![stretch isCopied])
        {
          [encoded addObject: @(i)];
          continue;
        }
      if ([self isCancelled]
          || ![self copyStretch: stretch to: [self partPathOfStretch: i]
                          depth: &depth])
        {
          [self cancelTasksAndWait];
          return NO;
        }
      [self didWork: stretch.frameCount * kCostOfCopying];
    }
  copied = -[begin timeIntervalSinceNow];
  if (![self waitForTasks] || [self isCancelled])
    return NO;
  rendered = -[begin timeIntervalSinceNow];
  if ([encoded count] > 0)
    {
      if (![self encodeStretches: encoded depth: &depth])
        return NO;
      [self didWork: _plan.encodedFrames * kCostOfEncoding];
      if (!_plan.needsParameterSetsInStream && ![self checkParameterSets])
        return NO;
    }
  encodedAt = -[begin timeIntervalSinceNow];
  if ([self isCancelled] || ![self joinWithDepth: depth])
    return NO;
  joined = -[begin timeIntervalSinceNow];
  [self didWork: _plan.frameCount * kCostOfJoining];
  if (![self verify])
    return NO;
  /* For whoever wants to know where the time of an export went. */
  NSLog(@"Export of %@: copies after %.1f s, sound and rendered frames "
        @"after %.1f s, encoded after %.1f s, joined after %.1f s, checked "
        @"after %.1f s", [_path lastPathComponent], copied, rendered,
        encodedAt, joined, -[begin timeIntervalSinceNow]);
  return YES;
}

- (void)cancelTasksAndWait
{
  [_soundTask cancel];
  [_pictureTask cancel];
  while (![self tasksAreOver])
    [NSThread sleepForTimeInterval: 0.02];
}

- (void)threadMain
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  BOOL made = NO;
  @try
    {
      made = [self make];
    }
  @catch (NSException *exception)
    {
      [self failWith: @"%@", [exception reason]];
    }
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm removeItemAtPath: _folder error: NULL];
  NSError *error = nil;
  if (!made)
    {
      [fm removeItemAtPath: _path error: NULL];
      error = [self isCancelled]
        ? [NSError errorWithDomain: VEMediaEngineErrorDomain
                              code: VEMediaEngineErrorCancelled userInfo: nil]
        : _error ?: [NSError errorWithDomain: VESmartCopyErrorDomain code: 1
                                    userInfo: nil];
    }
  [self performSelectorOnMainThread: @selector(endWithError:)
                         withObject: error waitUntilDone: NO];
  [pool release];
}

- (void)endWithError:(NSError *)error
{
  void (^completion)(NSError *) = [[_completionHandler retain] autorelease];
  self.completionHandler = nil;
  self.progressHandler = nil;
  if (completion != nil)
    completion(error);
  [self autorelease];
}

- (void)start
{
  if (_started)
    return;
  if (_completionHandler == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"Nobody would learn how this copy ends"];
  _started = YES;
  double fps = [_settings[VEExportFPSKey] doubleValue];
  /* As the engine writes a frame rate into its profile. */
  double whole = round(fps * 1.001);
  if (fabs(fps - whole / 1.001) < 0.001)
    {
      _rateNumerator = (long long)whole * 1000;
      _rateDenominator = 1001;
    }
  else
    {
      _rateNumerator = llround(fps * 1000.0);
      _rateDenominator = 1000;
      while (_rateNumerator % 2 == 0 && _rateDenominator % 2 == 0)
        {
          _rateNumerator /= 2;
          _rateDenominator /= 2;
        }
      while (_rateNumerator % 5 == 0 && _rateDenominator % 5 == 0)
        {
          _rateNumerator /= 5;
          _rateDenominator /= 5;
        }
    }
  /* Until -endWithError:. */
  [self retain];
  [NSThread detachNewThreadSelector: @selector(threadMain) toTarget: self
                         withObject: nil];
}

@end
