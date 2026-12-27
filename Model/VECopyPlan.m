/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECopyPlan.h"
#import "VEClip.h"
#import "VECopySource.h"
#import "VEKeyframes.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VESubtitle.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VETransitionModel.h"

@interface VECopyStretch ()
@property (nonatomic, assign) NSInteger firstFrame;
@property (nonatomic, assign) NSInteger frameCount;
@property (nonatomic, strong) VECopySource *source;
@property (nonatomic, assign) NSInteger sourceFrame;
@property (nonatomic, copy) NSString *reason;
@end

@implementation VECopyRequest

- (void)dealloc
{
  [_codec release];
  [_obstacle release];
  [super dealloc];
}

@end

@implementation VECopyStretch

- (void)dealloc
{
  [_source release];
  [_reason release];
  [super dealloc];
}

- (BOOL)isCopied
{
  return _source != nil;
}

@end

/* As the engine counts (VEFrameForSeconds). */
static NSInteger Frame(double seconds, double fps)
{
  long long frame = llround(seconds * fps);
  return frame < 0 ? 0 : (NSInteger)frame;
}

/* As the engine writes a frame rate into its profile. */
static void Fraction(double fps, long long *num, long long *den)
{
  double whole = round(fps * 1.001);
  if (fabs(fps - whole / 1.001) < 0.001)
    {
      *num = (long long)whole * 1000;
      *den = 1001;
      return;
    }
  *num = llround(fps * 1000.0);
  *den = 1000;
}

static const double kWorthIt = 1.0 / 3.0;

@implementation VECopyPlan
{
  NSMutableArray<VECopyStretch *> *_made;
}

- (void)dealloc
{
  [_made release];
  [_stretches release];
  [_reason release];
  [_encoderArguments release];
  [_codec release];
  [super dealloc];
}

+ (NSString *)reasonAgainstCopyingWithRequest:(VECopyRequest *)request
                                      project:(VEProject *)project
{
  if (request == nil)
    return @"nothing was asked for";
  if (request.obstacle != nil)
    return request.obstacle;
  if (![@[ @"h264", @"hevc" ] containsObject: request.codec ?: @""])
    return @"the film is asked for in a codec that is not copied";
  /* Another shape than the project's puts bars beside the pictures. */
  if (request.width * project.settings.height
      != request.height * project.settings.width)
    return @"the film has another shape than the project";
  return nil;
}

static NSString *PathOfClip(VEClip *clip, VEProject *project)
{
  if (clip.assetID == nil || [clip isGap] || [clip isTitleClip])
    return nil;
  VEMediaAsset *asset = [project assetWithID: clip.assetID];
  if (asset == nil || asset.mediaType != VEMediaTypeVideo)
    return nil;
  /* Never the proxy: an export shows the file itself. */
  return [asset.fileURL path];
}

+ (NSArray<NSString *> *)pathsOfSourcesForProject:(VEProject *)project
                                          request:(VECopyRequest *)request
{
  NSMutableArray<NSString *> *paths = [NSMutableArray array];
  if ([self reasonAgainstCopyingWithRequest: request project: project] != nil)
    return paths;
  for (VEClip *clip in project.timeline.mainTrack.clips)
    {
      NSString *path = PathOfClip(clip, project);
      if (path != nil && ![paths containsObject: path])
        [paths addObject: path];
    }
  return paths;
}

#pragma mark - What a file is like

/* Why none of a file's pictures can be in this film as they are. */
static NSString *ReasonAgainstSource(VECopySource *source,
                                     VECopyRequest *settings)
{
  if (source == nil)
    return @"the file was not read";
  if (source.reasonAgainstCopying != nil)
    return source.reasonAgainstCopying;
  BOOL h264 = [source.codec isEqualToString: @"h264"];
  BOOL hevc = [source.codec isEqualToString: @"hevc"];
  if ((!h264 && !hevc) || ![source.codec isEqualToString: settings.codec])
    return [NSString stringWithFormat: @"it is %@, which was not asked for",
                     source.codec];
  NSArray *profiles = h264
    ? @[ @"Constrained Baseline", @"Main", @"High" ] : @[ @"Main" ];
  if (![profiles containsObject: source.profile ?: @""])
    return [NSString stringWithFormat: @"its profile is %@", source.profile];
  if (![source.pixelFormat isEqualToString: @"yuv420p"])
    return [NSString stringWithFormat: @"its pixels are %@",
                     source.pixelFormat];
  BOOL large = source.width * source.height > 1920 * 1088;
  NSInteger highest = h264 ? (large ? 51 : 42) : (large ? 153 : 123);
  if (source.level <= 0 || source.level > highest)
    return [NSString stringWithFormat: @"its level is %ld", (long)source.level];
  if (source.width != settings.width || source.height != settings.height)
    return [NSString stringWithFormat: @"its pictures are %ldx%ld",
                     (long)source.width, (long)source.height];
  long long num = 0, den = 1;
  Fraction(settings.fps, &num, &den);
  if (source.rateNumerator * den != source.rateDenominator * num)
    return [NSString stringWithFormat: @"it has %ld/%ld pictures a second",
                     (long)source.rateNumerator, (long)source.rateDenominator];
  NSString *unknown = @"unknown";
  if (![@[ @"tv", unknown ] containsObject: source.colorRange])
    return @"its colours use the full range";
  if (!([source.colorSpace isEqualToString: @"bt709"]
        || ([source.colorSpace isEqualToString: unknown]
            && source.height >= 720)))
    return [NSString stringWithFormat: @"its colours are %@, not BT.709",
                     source.colorSpace];
  if (![@[ @"bt709", unknown ] containsObject: source.colorTransfer]
      || ![@[ @"bt709", unknown ] containsObject: source.colorPrimaries])
    return @"its colours are not BT.709";
  return nil;
}

#pragma mark - What a clip does to its pictures

static NSString *ReasonAgainstClip(VEClip *clip)
{
  if (clip.speed != 1.0 || [clip.speedKeyframes count] > 0
      || clip.isReversed || clip.isFrozen)
    return @"the clip's speed is changed";
  if (clip.opacity != 1.0)
    return @"the clip is not opaque";
  if (clip.flipHorizontal || clip.flipVertical || clip.rotationDegrees != 0.0
      || clip.fillsFrame)
    return @"the clip is flipped, turned or made to fill the frame";
  if (clip.autoMotionPreset != VEAutoMotionPresetNone)
    return @"the clip moves";
  if ([clip.effects count] > 0)
    return @"the clip has an effect";
  if (clip.blendMode != VEBlendModeNormal)
    return @"the clip has a blend mode";
  if (clip.stabilizationEnabled)
    return @"the clip is stabilized";
  return nil;
}

/* Marks the frames of a clip, counted from its first, at which its picture
 * is changed for a while. */
static void MarkChangesOfClip(VEClip *clip, NSInteger length, double fps,
                              BOOL *changed)
{
  void (^mark)(NSInteger, NSInteger) = ^(NSInteger from, NSInteger to) {
    for (NSInteger f = MAX((NSInteger)0, from); f < MIN(length, to); f++)
      changed[f] = YES;
  };
  if (clip.opacityFadeInDuration > 0.0)
    mark(0, Frame(clip.opacityFadeInDuration, fps) + 2);
  if (clip.opacityFadeOutDuration > 0.0)
    mark(length - Frame(clip.opacityFadeOutDuration, fps) - 2, length);

  struct { VEKeyframes *track; double rest; } tracks[] = {
    { clip.opacityKeyframes, 1.0 }, { clip.scaleKeyframes, 1.0 },
    { clip.positionXKeyframes, 0.0 }, { clip.positionYKeyframes, 0.0 },
    { clip.rotationKeyframes, 0.0 } };
  for (size_t i = 0; i < sizeof(tracks) / sizeof(tracks[0]); i++)
    {
      VEKeyframes *track = tracks[i].track;
      if (track.isEmpty)
        continue;
      NSArray<NSNumber *> *times = [track keyTimes];
      NSUInteger keys = [times count];
      double rest = tracks[i].rest;
      BOOL curved = NO;
      for (NSNumber *time in times)
        if ([track styleAtTime: [time doubleValue]] == VEKeyframeStyleSmooth)
          curved = YES;
      /* Before the first key the value is the first key's, after the last
       * one the last key's. Between two keys it is at rest only when it is
       * so at both and travels in a straight line or not at all; a curve
       * can leave and come back, and takes its way from the keys around
       * it. Two frames to each side are left to the encoder. */
      double firstTime = [times[0] doubleValue];
      double lastTime = [times[keys - 1] doubleValue];
      if (fabs([track valueAtTime: firstTime] - rest) > 1e-9)
        mark(0, Frame(firstTime, fps) + 2);
      if (fabs([track valueAtTime: lastTime] - rest) > 1e-9)
        mark(Frame(lastTime, fps) - 2, length);
      for (NSUInteger k = 0; k + 1 < keys; k++)
        {
          double from = [times[k] doubleValue];
          double to = [times[k + 1] doubleValue];
          if (curved || fabs([track valueAtTime: from] - rest) > 1e-9
              || fabs([track valueAtTime: to] - rest) > 1e-9)
            mark(Frame(from, fps) - 2, Frame(to, fps) + 2);
        }
    }
}

#pragma mark - The plan

- (void)addFrames:(NSInteger)count
               at:(NSInteger)first
           source:(VECopySource *)source
      sourceFrame:(NSInteger)sourceFrame
           reason:(NSString *)reason
{
  if (count <= 0)
    return;
  VECopyStretch *last = [_made lastObject];
  /* Pictures that follow each other in the file, as after a cut where a
   * group of pictures begins, go on as one copy. */
  if (last != nil && last.source == source
      && (source == nil
          || last.sourceFrame + last.frameCount == sourceFrame))
    {
      last.frameCount += count;
      return;
    }
  VECopyStretch *stretch = [[VECopyStretch new] autorelease];
  stretch.firstFrame = first;
  stretch.frameCount = count;
  stretch.source = source;
  stretch.sourceFrame = sourceFrame;
  stretch.reason = reason;
  [_made addObject: stretch];
}

/* The frames from..to of the film show a clip's file from the picture
 * sourceFrame on, unchanged. */
- (void)planRunFrom:(NSInteger)from
                 to:(NSInteger)to
             source:(VECopySource *)source
        sourceFrame:(NSInteger)sourceFrame
           settings:(VECopyRequest *)settings
{
  NSInteger count = to - from;
  NSInteger usable = MIN(count, source.frameCount - sourceFrame);
  NSInteger begin = usable > 0
    ? [source beginningAtOrAfterFrame: sourceFrame] : NSNotFound;
  NSInteger end = usable > 0
    ? [source endAtOrBeforeFrame: sourceFrame + usable] : 0;
  if (begin == NSNotFound || end <= begin)
    {
      [self addFrames: count at: from source: nil sourceFrame: 0
               reason: @"no group of pictures begins and ends in it"];
      return;
    }
  if (settings.bitsPerSecond > 0.0
      && [source bitrateFromFrame: begin count: end - begin]
           > settings.bitsPerSecond)
    {
      [self addFrames: count at: from source: nil sourceFrame: 0
               reason: @"it has more bits a second than were asked for"];
      return;
    }
  [self addFrames: begin - sourceFrame at: from source: nil sourceFrame: 0
           reason: @"before the first picture that a decoder can begin with"];
  [self addFrames: end - begin at: from + (begin - sourceFrame)
           source: source sourceFrame: begin reason: nil];
  [self addFrames: sourceFrame + count - end at: from + (end - sourceFrame)
           source: nil sourceFrame: 0
           reason: @"after the last picture that the others do not need"];
}

+ (instancetype)planForProject:(VEProject *)project
                       request:(VECopyRequest *)request
                       sources:(NSDictionary<NSString *, VECopySource *> *)sources
                 mixesEncoders:(BOOL)mixesEncoders
{
  VECopyPlan *plan = [[self new] autorelease];
  [plan planProject: project settings: request sources: sources
      mixesEncoders: mixesEncoders];
  return plan;
}

- (void)planProject:(VEProject *)project
           settings:(VECopyRequest *)settings
            sources:(NSDictionary<NSString *, VECopySource *> *)sources
      mixesEncoders:(BOOL)mixesEncoders
{
  double fps = settings.fps;
  _made = [NSMutableArray new];
  _frameCount = MAX((NSInteger)1,
                    Frame([project.timeline totalDuration], fps));
  NSString *never = [VECopyPlan reasonAgainstCopyingWithRequest: settings
                                                        project: project];
  if (never != nil)
    {
      [self encodeAllBecause: never];
      return;
    }

  /* What lies over the storyline, and why. */
  NSInteger total = _frameCount;
  NSMutableData *coverData = [NSMutableData dataWithLength: total];
  char *cover = [coverData mutableBytes];
  void (^lay)(double, double, char) = ^(double start, double end, char what) {
    NSInteger to = MIN(total, Frame(end, fps) + 2);
    for (NSInteger f = MAX((NSInteger)0, Frame(start, fps) - 2); f < to; f++)
      cover[f] = what;
  };
  for (VETrack *track in project.timeline.tracks)
    if (track.kind != VETrackKindMain && !track.hidden
        && track.mediaType == VETrackMediaTypeVideo)
      for (VEClip *clip in track.clips)
        lay(clip.timelineStart, [clip timelineEnd], 't');
  for (VESubtitle *subtitle in project.subtitles)
    lay(subtitle.startTime, subtitle.endTime, 's');

  /* The storyline as the engine lays it out: clip after clip, each as
   * long as its rounded ends say, less what it shares with the next. */
  NSArray<VEClip *> *clips = project.timeline.mainTrack.clips;
  NSInteger position = 0;
  NSInteger planned = 0;
  for (NSUInteger i = 0; i < [clips count]; i++)
    {
      VEClip *clip = clips[i];
      VEClip *next = i + 1 < [clips count] ? clips[i + 1] : nil;
      NSInteger length = MAX((NSInteger)1, Frame([clip timelineEnd], fps)
                                           - Frame(clip.timelineStart, fps));
      NSInteger shared = next == nil ? 0
        : MAX((NSInteger)0, Frame([clip timelineEnd], fps)
                            - Frame(next.timelineStart, fps));
      NSInteger first = position;
      position += length - shared;
      /* What an earlier clip has not planned yet. */
      NSInteger from = MAX(first, planned);
      NSInteger to = MIN(total, next == nil ? first + length : position);
      if (to <= from)
        continue;
      planned = to;

      NSString *path = PathOfClip(clip, project);
      VECopySource *source = path == nil ? nil : sources[path];
      NSString *reason = path == nil
        ? @"it is no film file (a title, a gap or a still image)"
        : ReasonAgainstSource(source, settings) ?: ReasonAgainstClip(clip);
      if (reason == nil && project.timeline.mainTrack.hidden)
        reason = @"its track is hidden";
      /* The model keeps the storyline where the engine puts it; were it
       * not so, every later frame would be another picture. */
      if (reason == nil && first != Frame(clip.timelineStart, fps))
        reason = @"the clip is not where the storyline's lengths put it";
      if (reason != nil)
        {
          [self addFrames: to - from at: from source: nil sourceFrame: 0
                   reason: reason];
          continue;
        }

      NSMutableData *changedData = [NSMutableData dataWithLength: length + 1];
      BOOL *changed = [changedData mutableBytes];
      MarkChangesOfClip(clip, length, fps, changed);
      /* A transition changes the pictures for as long as it lasts, to
       * either side of the cut, and somewhat more to be sure. */
      VEClip *previous = i > 0 ? clips[i - 1] : nil;
      double in = MAX(clip.transitionIn.durationSeconds,
                      previous.transitionOut.durationSeconds);
      double out = MAX(clip.transitionOut.durationSeconds,
                       next.transitionIn.durationSeconds);
      NSInteger inFrames = in > 0.0 ? Frame(in, fps) + 3 : 0;
      NSInteger outFrames = out > 0.0 ? Frame(out, fps) + 3 : 0;

      NSInteger sourceIn = Frame(clip.sourceIn, fps);
      NSInteger run = from;
      for (NSInteger f = from; f <= to; f++)
        {
          NSInteger own = f - first;
          NSString *why = nil;
          if (f < to)
            {
              if (own < inFrames || own >= length - outFrames)
                why = @"a transition";
              else if (changed[own])
                why = @"the clip's picture is changed here (a zoom, a "
                      @"move, a fade)";
              else if (cover[f] == 't')
                why = @"a title or an overlay lies over it";
              else if (cover[f] == 's')
                why = @"a subtitle is burnt into it";
            }
          if (f < to && why == nil)
            continue;
          if (f > run)
            [self planRunFrom: run to: f source: source
                  sourceFrame: sourceIn + (run - first) settings: settings];
          if (f < to)
            [self addFrames: 1 at: f source: nil sourceFrame: 0 reason: why];
          run = f + 1;
        }
    }
  if (planned < total)
    [self addFrames: total - planned at: planned source: nil sourceFrame: 0
             reason: @"the storyline ends before the film does"];

  [self chooseStreamsMixing: mixesEncoders];
}

- (void)encodeAllBecause:(NSString *)reason
{
  [_made removeAllObjects];
  [self addFrames: _frameCount at: 0 source: nil sourceFrame: 0
           reason: reason];
  [_reason release];
  _reason = [reason copy];
  [self finish];
}

static NSString *KindOf(VECopySource *source)
{
  return source.parameterSetsID ?: source.path;
}

/* All pictures of a film are decoded with one set of parameters unless it
 * is said that players may be asked for more. */
- (void)chooseStreamsMixing:(BOOL)mixes
{
  NSMutableDictionary<NSString *, NSNumber *> *frames =
    [NSMutableDictionary dictionary];
  NSMutableDictionary<NSString *, VECopySource *> *examples =
    [NSMutableDictionary dictionary];
  NSInteger copied = 0;
  for (VECopyStretch *stretch in _made)
    if ([stretch isCopied])
      {
        NSString *kind = KindOf(stretch.source);
        frames[kind] = @([frames[kind] integerValue] + stretch.frameCount);
        examples[kind] = stretch.source;
        copied += stretch.frameCount;
      }
  if (copied == 0)
    {
      NSString *reason = @"no frame can be copied";
      for (VECopyStretch *stretch in _made)
        reason = [NSString stringWithFormat: @"no frame can be copied: %@",
                           stretch.reason];
      [self encodeAllBecause: [_made count] == 1 ? reason
                              : @"no frame can be copied"];
      return;
    }

  BOOL h264 = [[[examples allValues] firstObject].codec
                isEqualToString: @"h264"];
  BOOL oneKind = [frames count] == 1;
  VECopySource *only = [[examples allValues] firstObject];
  if (oneKind && (copied == _frameCount
                  || only.continuingEncoderArguments != nil))
    _encoderArguments = [only.continuingEncoderArguments copy];
  else if (mixes && h264)
    _needsParameterSetsInStream = YES;
  else
    {
      /* The kind that gives the most, if our encoder can go on with it. */
      NSString *best = nil;
      for (NSString *kind in frames)
        if (examples[kind].continuingEncoderArguments != nil
            && (best == nil
                || [frames[kind] integerValue] > [frames[best] integerValue]))
          best = kind;
      if (best == nil)
        {
          [self encodeAllBecause:
            @"the frames that must be encoded cannot be written with the "
            @"parameter sets of the files, and a film that changes them on "
            @"the way is not what every player reads"];
          return;
        }
      NSArray<VECopyStretch *> *all = [[_made copy] autorelease];
      [_made removeAllObjects];
      for (VECopyStretch *stretch in all)
        {
          BOOL kept = ![stretch isCopied]
                      || [KindOf(stretch.source) isEqualToString: best];
          [self addFrames: stretch.frameCount at: stretch.firstFrame
                   source: kept ? stretch.source : nil
              sourceFrame: kept ? stretch.sourceFrame : 0
                   reason: kept ? stretch.reason
                     : @"its file is encoded differently from the one "
                       @"that most of the film is copied from"];
        }
      _encoderArguments = [examples[best].continuingEncoderArguments copy];
    }
  [self finish];
  if (_copiedFrames < kWorthIt * _frameCount)
    [self encodeAllBecause: [NSString stringWithFormat:
      @"only %ld of %ld frames could be copied, which is not worth it",
      (long)_copiedFrames, (long)_frameCount]];
}

- (void)finish
{
  _copiedFrames = 0;
  _reorderDepth = 0;
  [_codec release];
  _codec = nil;
  for (VECopyStretch *stretch in _made)
    if ([stretch isCopied])
      {
        _copiedFrames += stretch.frameCount;
        _reorderDepth = MAX(_reorderDepth, stretch.source.reorderDepth);
        if (_codec == nil)
          _codec = [stretch.source.codec copy];
      }
  _encodedFrames = _frameCount - _copiedFrames;
  if (_copiedFrames == 0)
    {
      [_encoderArguments release];
      _encoderArguments = nil;
      _needsParameterSetsInStream = NO;
    }
  [_stretches release];
  _stretches = [_made copy];
}

- (double)pictureBytesWithBitsPerSecond:(double)bitsPerSecond
                        framesPerSecond:(double)fps
{
  double bytes = 0.0;
  for (VECopyStretch *stretch in _stretches)
    {
      double seconds = stretch.frameCount / fps;
      bytes += seconds / 8.0 * ([stretch isCopied]
        ? [stretch.source bitrateFromFrame: stretch.sourceFrame
                                     count: stretch.frameCount]
        : bitsPerSecond);
    }
  return bytes;
}

- (NSString *)summary
{
  NSMutableString *text = [NSMutableString stringWithFormat:
    @"%ld of %ld frames are copied", (long)_copiedFrames, (long)_frameCount];
  if (_reason != nil)
    [text appendFormat: @": %@", _reason];
  for (VECopyStretch *stretch in _stretches)
    {
      if ([stretch isCopied])
        [text appendFormat: @"\n%ld+%ld copied from %@ at picture %ld",
              (long)stretch.firstFrame, (long)stretch.frameCount,
              [stretch.source.path lastPathComponent],
              (long)stretch.sourceFrame];
      else
        [text appendFormat: @"\n%ld+%ld encoded: %@",
              (long)stretch.firstFrame, (long)stretch.frameCount,
              stretch.reason];
    }
  return text;
}

@end
