/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClipFilters.h"

#import <math.h>

#import "VEAudioEffect.h"
#import "VEClip+Frame.h"
#import "VEDuckingEffect.h"
#import "VEEffectCatalog.h"
#import "VEMediaAsset.h"
#import "VEMediaEngine.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETitleRenderer.h"
#import "VETrack.h"
#import "VETransitionModel.h"

NSString *VENum(double value)
{
  char buf[64];
  snprintf(buf, sizeof(buf), "%.6g", value);
  for (char *p = buf; *p; p++)
    if (*p == ',')
      *p = '.';
  return @(buf);
}

static int EvenPixels(double pixels)
{
  return 2 * (int)lround(pixels / 2.0);
}

void VEMosaicGeometry(char *text, size_t length, VEMosaicArea area,
                      int filmWidth, int filmHeight, int width, int height)
{
  int left = 2 * (int)floor(area.left * width / 2.0 + 1e-6);
  int right = 2 * (int)ceil(area.right * width / 2.0 - 1e-6);
  int top = 2 * (int)floor(area.top * height / 2.0 + 1e-6);
  int bottom = 2 * (int)ceil(area.bottom * height / 2.0 - 1e-6);
  int block = MAX(2, EvenPixels(area.block));
  /* The filter brings the place from the film's pixels to those of the
   * picture and cuts off what is behind the point; a quarter more keeps
   * the number. The squares it takes as they are. */
  double x = (double)filmWidth / width, y = (double)filmHeight / height;
  snprintf(text, length, "%.3f/%.3f:%.3fx%.3f:%dx%d",
           (left + 0.25) * x, (top + 0.25) * y,
           (MIN(right, width & ~1) - left + 0.25) * x,
           (MIN(bottom, height) - top + 0.25) * y, block, block);
  for (char *p = text; *p; p++)
    if (*p == ',')
      *p = '.';
}

int VEFrameForSeconds(double seconds, double fps)
{
  int f = (int) llround(seconds * fps);
  return f < 0 ? 0 : f;
}

/* Fraction encoding for avfilter.eq parameters: its option parser has been
 * observed to reject decimal strings depending on ambient locale state at
 * filter init time, while integer fraction expressions always parse. */
static NSString *VEFraction(double value)
{
  long scaled = lround(value * 1000.0);
  return [NSString stringWithFormat: @"%ld/1000", scaled];
}

/* MLT's volume filter reads its level in decibels. */
static double VEDecibels(double factor)
{
  return factor > 1e-6 ? 20.0 * log10(factor) : -120.0;
}

static NSError *VEEffectError(NSString *message)
{
  return [NSError errorWithDomain: VEMediaEngineErrorDomain
                             code: VEMediaEngineErrorServiceUnavailable
                         userInfo: @{ NSLocalizedDescriptionKey: message }];
}

#pragma mark - Curves

enum { kMaxValues = 5, kStepsBetweenBends = 16 };

/* An MLT animation of up to five values that change together. The sampler
 * says what they are at a frame, and the bends are the frames where they
 * may change direction; between two bends the curve is followed in steps.
 * Values that never change give a plain constant. */
static NSString *VEAnimation(NSIndexSet *bends, int count,
                             void (^sample)(int frame, double *values),
                             NSString *(^text)(const double *values))
{
  NSMutableIndexSet *frames = [NSMutableIndexSet indexSet];
  NSUInteger from = [bends firstIndex];
  while (from != NSNotFound)
    {
      [frames addIndex: from];
      NSUInteger to = [bends indexGreaterThanIndex: from];
      if (to != NSNotFound)
        {
          NSUInteger steps = MIN(to - from, (NSUInteger)kStepsBetweenBends);
          for (NSUInteger i = 1; i < steps; i++)
            [frames addIndex: from + (to - from) * i / steps];
        }
      from = to;
    }

  /* A frame whose values lie on the line between its neighbours says
   * nothing new. */
  NSMutableArray<NSString *> *keys = [NSMutableArray array];
  double before[kMaxValues], here[kMaxValues], after[kMaxValues];
  double beforeFrame = 0.0;
  NSUInteger frame = [frames firstIndex];
  sample((int)frame, here);
  while (frame != NSNotFound)
    {
      NSUInteger next = [frames indexGreaterThanIndex: frame];
      BOOL needed = [keys count] == 0 || next == NSNotFound;
      if (next != NSNotFound)
        sample((int)next, after);
      if (!needed)
        {
          double part = (frame - beforeFrame) / (next - beforeFrame);
          for (int i = 0; i < count; i++)
            if (fabs(before[i] + (after[i] - before[i]) * part - here[i])
                > 1e-6 * (1.0 + fabs(here[i])))
              needed = YES;
        }
      if (needed)
        {
          [keys addObject: [NSString stringWithFormat: @"%lu=%@",
                                     (unsigned long)frame, text(here)]];
          memcpy(before, here, sizeof(before));
          beforeFrame = frame;
        }
      memcpy(here, after, sizeof(here));
      frame = next;
    }

  NSString *first = [keys firstObject];
  NSString *value =
    [first substringFromIndex: NSMaxRange([first rangeOfString: @"="])];
  if ([keys count] == 1
      || ([keys count] == 2 && [[keys lastObject] hasSuffix:
                                 [@"=" stringByAppendingString: value]]))
    return value;
  return [keys componentsJoinedByString: @";"];
}

#pragma mark -

@implementation VEFilterSpec

@synthesize service = _service;
@synthesize settings = _settings;

+ (instancetype)filterWithService:(NSString *)service
                         settings:(NSDictionary<NSString *, NSString *> *)settings
{
  VEFilterSpec *spec = [[self new] autorelease];
  spec->_service = [service copy];
  spec->_settings = [settings copy];
  return spec;
}

- (void)dealloc
{
  [_service release];
  [_settings release];
  [super dealloc];
}

@end

/* Moves ease in and out rather than travelling at one speed: the effects
 * machines called this smooth motion, and it is what makes a move look
 * driven rather than slid. */
double VEEasedProgress(double p)
{
  if (p <= 0.0)
    return 0.0;
  if (p >= 1.0)
    return 1.0;
  return p < 0.5 ? 2.0 * p * p : 1.0 - 2.0 * (1.0 - p) * (1.0 - p);
}

BOOL VEMoveStartForTransition(NSString *transitionID, VEMoveStart *out)
{
  if ([transitionID isEqualToString: VETransitionSqueeze])
    *out = (VEMoveStart){ 1.0, 0.0, 0.0, 1.0, 0.0 };
  else if ([transitionID isEqualToString: VETransitionGrowIn])
    *out = (VEMoveStart){ 0.5, 0.5, 0.0, 0.0, 0.0 };
  else if ([transitionID isEqualToString: VETransitionFlyIn])
    *out = (VEMoveStart){ 0.64, 0.08, 0.30, 0.30, -15.0 };
  else
    return NO;
  return YES;
}

#pragma mark - Looks

/* A look mixes each of red, green and blue anew from all three. */
typedef struct
{
  NSString *effectID;
  double mix[9];
} VELookMix;

static const VELookMix kLookMixes[] = {
  { @"black-white", { 0.2126, 0.7152, 0.0722,
                      0.2126, 0.7152, 0.0722,
                      0.2126, 0.7152, 0.0722 } },
  /* The usual numbers for sepia, darker so that white does not clip. */
  { @"sepia", { 0.291, 0.569, 0.140,
                0.258, 0.508, 0.124,
                0.201, 0.395, 0.097 } },
  { @"warm", { 1.08, 0.0, 0.0,  0.0, 1.01, 0.0,  0.0, 0.0, 0.83 } },
  { @"cool", { 0.84, 0.0, 0.0,  0.0, 0.99, 0.0,  0.0, 0.0, 1.10 } }
};

/* Or it changes contrast, saturation, brightness and the middle of red and
 * blue: what is added to each when all of the look is there. */
typedef struct
{
  NSString *effectID;
  double contrast, saturation, brightness, red, blue;
} VELookTone;

static const VELookTone kLookTones[] = {
  { @"faded", -0.30, -0.45, 0.04, 0.0, 0.0 },
  { @"vintage", -0.12, -0.35, 0.0, 0.12, -0.18 },
  { @"dramatic", 0.30, 0.30, -0.04, 0.0, 0.0 },
  { @"vivid", 0.12, 0.45, 0.0, 0.0, 0.0 }
};

static VEFilterSpec *VEFilterForLook(NSString *effectID, double amount)
{
  for (size_t i = 0; i < sizeof(kLookMixes) / sizeof(kLookMixes[0]); i++)
    if ([effectID isEqualToString: kLookMixes[i].effectID])
      {
        NSMutableDictionary *settings = [NSMutableDictionary dictionary];
        const char *channels = "rgb";
        for (int j = 0; j < 9; j++)
          {
            double plain = j / 3 == j % 3 ? 1.0 : 0.0;
            settings[[NSString stringWithFormat: @"av.%c%c", channels[j / 3],
                               channels[j % 3]]] =
              VEFraction(plain + (kLookMixes[i].mix[j] - plain) * amount);
          }
        return [VEFilterSpec filterWithService: @"avfilter.colorchannelmixer"
                                      settings: settings];
      }
  for (size_t i = 0; i < sizeof(kLookTones) / sizeof(kLookTones[0]); i++)
    if ([effectID isEqualToString: kLookTones[i].effectID])
      {
        VELookTone tone = kLookTones[i];
        return [VEFilterSpec filterWithService: @"avfilter.eq" settings: @{
          @"av.contrast": VEFraction(1.0 + tone.contrast * amount),
          @"av.saturation": VEFraction(1.0 + tone.saturation * amount),
          @"av.brightness": VEFraction(tone.brightness * amount),
          @"av.gamma_r": VEFraction(1.0 + tone.red * amount),
          @"av.gamma_b": VEFraction(1.0 + tone.blue * amount) }];
      }
  return nil;
}

@implementation VEClipFilters
{
  VEClip *_clip;
  VEProject *_project;
  VEFilmFormat _format;
  int _last;          // the clip's last frame
  int _heldFrom;      // from here on its picture stands still
  /* A movement that takes the clip's length may have begun before the
   * clip, which is then a part of a split one, and end after it. */
  int _motionFrom;    // how many of its frames are over
  int _motionLast;    // its last frame
}

- (instancetype)initWithClip:(VEClip *)clip
                     project:(VEProject *)project
                      format:(VEFilmFormat)format
                lengthFrames:(int)lengthFrames
                  heldFrames:(int)heldFrames
{
  self = [super init];
  if (self != nil)
    {
      _clip = [clip retain];
      _project = [project retain];
      _format = format;
      _last = MAX(0, lengthFrames - 1);
      _heldFrom = MAX(0, _last + 1 - heldFrames);
      _motionFrom = VEFrameForSeconds(clip.motionOffset, format.fps);
      _motionLast = clip.motionLength > 0.0
        ? MAX(1, VEFrameForSeconds(clip.motionLength, format.fps)) - 1
        : _last;
    }
  return self;
}

- (void)dealloc
{
  [_clip release];
  [_project release];
  [_grainMap release];
  [_clickRings release];
  [super dealloc];
}

#pragma mark - Effects

+ (VEFilterSpec *)filterForEffect:(VEEffect *)effect
                           format:(VEFilmFormat)format
                            error:(NSError **)error
{
  NSString *eid = effect.effectID;
  double (^number)(NSString *) = ^double(NSString *name) {
    return [effect valueForParameterNamed: name];
  };
  NSString *service = nil;
  NSDictionary<NSString *, NSString *> *settings = nil;

  VEFilterSpec *look =
    VEFilterForLook(eid, [effect valueForParameterNamed: @"amount"]);
  if (look != nil)
    return look;
  if ([eid isEqualToString: @"brightness"])
    {
      service = @"brightness";
      settings = @{ @"level": VENum(number(@"level")) };
    }
  else if ([eid isEqualToString: @"contrast"])
    {
      service = @"avfilter.eq";
      settings = @{ @"av.contrast": VEFraction(number(@"level")) };
    }
  else if ([eid isEqualToString: @"saturation"])
    {
      service = @"avfilter.eq";
      settings = @{ @"av.saturation": VEFraction(number(@"level")) };
    }
  else if ([eid isEqualToString: @"mask"])
    {
      /* frei0r's alphaspot numbers its parameters; its shapes are picked
       * by a value that it spreads over four kinds (rectangle, ellipse,
       * triangle, diamond), and its size counts from the middle to the
       * edge, so half the width and height the user sets. */
      service = @"frei0r.alphaspot";
      settings = @{
        @"0": number(@"ellipse") >= 0.5 ? @"0.3" : @"0.0",
        @"1": VENum(number(@"center-x")),
        @"2": VENum(number(@"center-y")),
        @"3": VENum(number(@"width") / 2.0),
        @"4": VENum(number(@"height") / 2.0),
        @"6": VENum(number(@"softness"))
      };
    }
  else if ([eid isEqualToString: @"mosaic"])
    {
      VEMosaicArea area = {
        MAX(0.0, number(@"center-x") - number(@"width") / 2.0),
        MAX(0.0, number(@"center-y") - number(@"height") / 2.0),
        MIN(1.0, number(@"center-x") + number(@"width") / 2.0),
        MIN(1.0, number(@"center-y") + number(@"height") / 2.0),
        number(@"block") / 100.0 * format.height
      };
      char text[200];
      VEMosaicGeometry(text, sizeof(text), area, format.width, format.height,
                       format.width, format.height);
      NSString *place = [NSString stringWithUTF8String: text];
      service = @"obscure";
      /* The parts of the frame are for VEObscureInScale in the engine; what
       * begins with an underscore is not written into the film. */
      settings = @{ @"start": place, @"end": place,
                    @"_left": VENum(area.left), @"_top": VENum(area.top),
                    @"_right": VENum(area.right),
                    @"_bottom": VENum(area.bottom),
                    @"_block": VENum(area.block) };
    }
  else if ([eid isEqualToString: @"lut"])
    {
      if (![[NSFileManager defaultManager]
             isReadableFileAtPath: effect.filePath ?: @""])
        {
          if (error)
            *error = VEEffectError([NSString stringWithFormat:
              _(@"The LUT file cannot be read: %@"),
              [effect.filePath length] > 0
                ? effect.filePath : _(@"no file was chosen")]);
          return nil;
        }
      service = @"avfilter.lut3d";
      settings = @{ @"av.file": effect.filePath };
    }
  else if ([eid isEqualToString: @"clicks"])
    {
      /* The file is the one with the rings, see VEClickRings. */
      service = @"avfilter.subtitles";
      settings = @{ @"av.filename": effect.filePath ?: @"" };
    }
  else if ([eid isEqualToString: @"grade"])
    {
      /* The nine numbers of a grade are named the same way in the model
       * and in the filter apart from the separator. */
      service = @"lift_gamma_gain";
      NSMutableDictionary *bands = [NSMutableDictionary dictionary];
      for (NSString *band in @[ @"lift", @"gamma", @"gain" ])
        for (NSString *channel in @[ @"r", @"g", @"b" ])
          bands[[NSString stringWithFormat: @"%@_%@", band, channel]] =
            VENum(number([NSString stringWithFormat: @"%@-%@",
                                   band, channel]));
      settings = bands;
    }
  else if ([eid isEqualToString: @"temperature"])
    {
      service = @"avfilter.colortemperature";
      settings = @{ @"av.temperature": VENum(number(@"kelvin")) };
    }
  else if ([eid isEqualToString: @"exposure"])
    {
      service = @"avfilter.exposure";
      settings = @{ @"av.exposure": VENum(number(@"stops")) };
    }
  else if ([eid isEqualToString: @"sharpen"])
    {
      service = @"avfilter.unsharp";
      settings = @{ @"av.luma_amount": VENum(number(@"amount")) };
    }
  else if ([eid isEqualToString: @"blur"])
    {
      /* box_blur radii are percent of frame size where 100% equals a
       * blur radius of 10% of the width; convert requested pixels. */
      NSString *percent = VENum(number(@"radius") * format.pixelScale
                                * 1000.0 / format.width);
      service = @"box_blur";
      settings = @{ @"hradius": percent, @"vradius": percent };
    }
  else if ([eid isEqualToString: @"crop"])
    {
      /* What is cut off is empty and the rest stays where it is. MLT's own
       * crop makes the rest fill the frame again. */
      double left = number(@"left"), top = number(@"top");
      service = @"qtcrop";
      settings = @{
        @"rect": [NSString stringWithFormat: @"%@%%/%@%%:%@%%x%@%%",
          VENum(left), VENum(top),
          VENum(MAX(0.0, 100.0 - left - number(@"right"))),
          VENum(MAX(0.0, 100.0 - top - number(@"bottom")))]
      };
    }
  else if ([eid isEqualToString: @"resize"])
    {
      double w = MAX(number(@"width"), 16.0) * format.pixelScale;
      double h = MAX(number(@"height"), 16.0) * format.pixelScale;
      service = @"qtblend";
      settings = @{
        @"rect": [NSString stringWithFormat: @"%@ %@ %@x%@ 1",
          VENum((format.width - w) / 2.0), VENum((format.height - h) / 2.0),
          VENum(w), VENum(h)] };
    }
  else if ([eid isEqualToString: @"opacity"])
    {
      service = @"brightness";
      settings = @{ @"level": @"1", @"alpha": VENum(number(@"opacity")) };
    }
  else
    {
      /* An effect from a plugin names its MLT filter and where each of
       * its numbers goes, so it needs nothing from the engine. */
      VEEffectDefinition *definition =
        [VEEffectCatalog definitionForEffectID: eid];
      if (definition.service == nil)
        {
          if (error)
            *error = VEEffectError([NSString stringWithFormat:
              _(@"The project uses the effect \"%@\", which this "
                @"installation does not have."), eid]);
          return nil;
        }
      service = definition.service;
      NSMutableDictionary *numbers = [NSMutableDictionary dictionary];
      for (VEEffectParameterSpec *spec in definition.parameters)
        numbers[spec.property] = VENum(number(spec.name));
      settings = numbers;
    }
  return [VEFilterSpec filterWithService: service settings: settings];
}

+ (VEFilterSpec *)filterForAudioEffect:(VEAudioEffect *)effect
{
  double (^number)(NSString *) = ^double(NSString *name) {
    return [effect valueForParameterNamed: name];
  };
  switch (effect.effectType)
    {
      case VEAudioEffectTypeEQ:
        return [VEFilterSpec filterWithService: @"volume" settings: @{
          @"level": VENum(number(@"gain")) }];

      case VEAudioEffectTypeCompressor:
        {
          /* MLT has no dedicated compressor; sox's compand takes a
           * transfer curve instead of threshold/ratio, so one is built:
           * unity gain below the threshold, then the ratio's slope above
           * it, continued past 0 dB since compand extrapolates a curve's
           * last segment. The name of the sox effect comes first, and
           * after the curve that nothing is added and that it was quiet
           * before the clip: it starts pressed down otherwise. */
          double threshold = MIN(number(@"threshold"), -0.1);
          double outAtZero = threshold - threshold / MAX(number(@"ratio"), 0.01);
          return [VEFilterSpec filterWithService: @"sox.compand" settings: @{
            @"effect": [NSString stringWithFormat:
              @"compand %@,%@ -70,-70,%@,%@,0,%@ 0 -90",
              VENum(number(@"attack") / 1000.0),
              VENum(number(@"release") / 1000.0),
              VENum(threshold), VENum(threshold), VENum(outAtZero)] }];
        }

      case VEAudioEffectTypeReverb:
        {
          /* sox's reverb takes its own six numbers, in percent/ms/dB
           * rather than the model's 0..1 knobs; wetDry has no direct sox
           * equivalent (the filter always keeps the dry signal unless run
           * wet-only), so it becomes how loud the reverb tail is added on
           * top of it. */
          NSString *room = VENum(number(@"roomSize") * 100.0);
          return [VEFilterSpec filterWithService: @"sox.reverb" settings: @{
            @"effect": [NSString stringWithFormat: @"reverb %@ %@ %@ 100 0 %@",
              room, VENum(number(@"damping") * 100.0), room,
              VENum(-20.0 + number(@"wetDry") * 20.0)] }];
        }

      case VEAudioEffectTypeNormalize:
        /* Single pass, so it needs no analysis run before playback. */
        return [VEFilterSpec filterWithService: @"dynamic_loudness" settings: @{
          @"target_loudness": VENum(number(@"target")) }];

      case VEAudioEffectTypeNoiseReduction:
        /* A gate, which closes on what is quieter than -35 dB: hiss and
         * hum between words go down by up to 30 dB, and what is louder
         * passes as it is. Real denoisers are not to be had: sox's needs
         * a sample of the noise alone, which the user is not asked for,
         * and those of FFmpeg give back their sound in blocks of their own
         * length, which MLT throws away. */
        return [VEFilterSpec filterWithService: @"avfilter.agate" settings: @{
          @"av.threshold": @"0.018",
          @"av.ratio": @"10",
          @"av.attack": @"2",
          @"av.release": @"100",
          @"av.range": VENum(pow(10.0, -30.0 * number(@"strength") / 20.0))
        }];
    }
  return nil;
}

#pragma mark - What changes over the clip's time

- (double)secondsAtFrame:(int)frame
{
  return frame / _format.fps;
}

- (double)valueOf:(VEKeyframes *)keyframes
          atFrame:(int)frame
          default:(double)value
{
  /* A key that is on the frame but for a rounding error counts from this
   * frame on. */
  return keyframes.isEmpty
    ? value : [keyframes valueAtTime: [self secondsAtFrame: frame] + 1e-6];
}

/* From nothing at the clip's first frame up to 1, and back to nothing at
 * its last. */
- (double)fadeAtFrame:(int)frame in:(double)inSeconds out:(double)outSeconds
{
  double level = 1.0;
  int inFrames = VEFrameForSeconds(inSeconds, _format.fps);
  int outFrames = VEFrameForSeconds(outSeconds, _format.fps);
  if (inFrames > 1)
    level *= MIN(1.0, frame / (double)(inFrames - 1));
  if (outFrames > 1)
    level *= MIN(1.0, (_last - frame) / (double)(outFrames - 1));
  return level;
}

- (void)addBend:(int)frame to:(NSMutableIndexSet *)bends
{
  if (frame > 0 && frame < _last)
    [bends addIndex: (NSUInteger)frame];
}

- (NSMutableIndexSet *)bendsOfKeyframes:(NSArray<VEKeyframes *> *)tracks
{
  NSMutableIndexSet *bends = [NSMutableIndexSet indexSetWithIndex: 0];
  [bends addIndex: (NSUInteger)_last];
  for (VEKeyframes *track in tracks)
    for (NSNumber *time in [track keyTimes])
      {
        /* The frame before a key is where a held value ends. */
        int frame = VEFrameForSeconds([time doubleValue], _format.fps);
        [self addBend: frame - 1 to: bends];
        [self addBend: frame to: bends];
      }
  return bends;
}

- (void)addBendsOfFadeIn:(double)inSeconds
                     out:(double)outSeconds
                      to:(NSMutableIndexSet *)bends
{
  [self addBend: VEFrameForSeconds(inSeconds, _format.fps) - 1 to: bends];
  [self addBend: _last - VEFrameForSeconds(outSeconds, _format.fps) + 1
             to: bends];
}

#pragma mark - Picture

- (BOOL)isOnStoryline
{
  return [_project.timeline.mainTrack.clips indexOfObjectIdenticalTo: _clip]
         != NSNotFound;
}

/* What a transition of a clip without a neighbour does to its picture. The
 * clips of the storyline have theirs mixed on the track. */
typedef NS_ENUM(NSInteger, VEEdgeKind)
{
  VEEdgeNone = 0,
  VEEdgeFade,
  VEEdgeWipeLeft,
  VEEdgeWipeRight,
  VEEdgeGrains,
  VEEdgeBlack,
  VEEdgeWhite,
  VEEdgeMove
};

typedef struct
{
  VEEdgeKind kind;
  double seconds;
  VEMoveStart move;
} VEEdge;

- (VEEdge)edgeOf:(VETransitionModel *)transition
{
  VEEdge edge = { VEEdgeNone, 0.0, { 0.0, 0.0, 1.0, 1.0, 0.0 } };
  NSString *tid = transition.transitionID;
  if (transition == nil || [tid isEqualToString: VETransitionCut]
      || [self isOnStoryline])
    return edge;
  edge.seconds = transition.durationSeconds;
  if (VEMoveStartForTransition(tid, &edge.move))
    edge.kind = VEEdgeMove;
  else if ([tid isEqualToString: VETransitionWipeLeft])
    edge.kind = VEEdgeWipeLeft;
  else if ([tid isEqualToString: VETransitionWipeRight])
    edge.kind = VEEdgeWipeRight;
  else if ([tid isEqualToString: VETransitionRandomDissolve])
    edge.kind = VEEdgeGrains;
  else if ([tid isEqualToString: VETransitionFadeToBlack]
           || [tid isEqualToString: VETransitionFadeFromBlack])
    edge.kind = VEEdgeBlack;
  else if ([tid isEqualToString: VETransitionFadeToWhite]
           || [tid isEqualToString: VETransitionFadeFromWhite])
    edge.kind = VEEdgeWhite;
  else
    edge.kind = VEEdgeFade;
  return edge;
}

static double VESecondsOfKind(VEEdge edge, VEEdgeKind kind)
{
  return edge.kind == kind ? edge.seconds : 0.0;
}

/* What a wipe, a random dissolve or a dip does to the picture before it
 * is put in its place. At the clip's end everything runs the other way
 * round: a wipe to the right uncovers the clip from the left when it
 * comes and covers it from the left when it goes. */
- (NSArray<VEFilterSpec *> *)filtersOfEdge:(VEEdge)edge atStart:(BOOL)atStart
{
  double in = atStart ? edge.seconds : 0.0;
  double out = atStart ? 0.0 : edge.seconds;
  NSMutableIndexSet *bends = [self bendsOfKeyframes: @[]];
  [self addBendsOfFadeIn: in out: out to: bends];
  void (^part)(int, double *) = ^(int frame, double *v) {
    v[0] = [self fadeAtFrame: frame in: in out: out];
  };
  switch (edge.kind)
    {
      case VEEdgeWipeLeft:
      case VEEdgeWipeRight:
        {
          BOOL fromLeft = (edge.kind == VEEdgeWipeRight) == atStart;
          return @[ [VEFilterSpec filterWithService: @"qtcrop" settings: @{
            @"rect": VEAnimation(bends, 1, part, ^(const double *v) {
              return [NSString stringWithFormat: @"%@%%/0%%:%@%%x100%%",
                               VENum(fromLeft ? 0.0 : 100.0 * (1.0 - v[0])),
                               VENum(100.0 * v[0])];
            }) }] ];
        }

      case VEEdgeGrains:
        {
          int frames = MIN(MAX(1, VEFrameForSeconds(edge.seconds, _format.fps)),
                           _last + 1);
          /* Counted from the filter's own first frame, and only there for
           * as long as it takes: it coarsens the colours. */
          return @[ [VEFilterSpec filterWithService: @"shape" settings: @{
            @"resource": _grainMap,
            @"use_luminance": @"1",
            @"in": VENum(atStart ? 0 : _last - frames + 1),
            @"out": VENum(atStart ? frames - 1 : _last),
            @"mix": [NSString stringWithFormat: atStart
                      ? @"0=0;%d=100" : @"0=100;%d=0", MAX(1, frames - 1)],
            @"audio_match": @"0" }] ];
        }

      case VEEdgeBlack:
      case VEEdgeWhite:
        {
          BOOL white = edge.kind == VEEdgeWhite;
          NSString *level = VEAnimation(bends, 1, part, ^(const double *v) {
            return VENum(white ? 1.0 - v[0] : v[0]);
          });
          NSString *end = white ? @"min" : @"max";
          NSMutableDictionary *settings = [NSMutableDictionary dictionary];
          for (NSString *channel in @[ @"r", @"g", @"b" ])
            settings[[NSString stringWithFormat: @"av.%@o%@", channel, end]] =
              level;
          return @[ [VEFilterSpec filterWithService: @"avfilter.colorlevels"
                                           settings: settings] ];
        }

      case VEEdgeNone:
      case VEEdgeFade:
      case VEEdgeMove:
        break;
    }
  return @[];
}

/* Where a move has carried the frame, as a part of the frame, and how far
 * it is turned. */
- (VEMoveStart)moveOfEdge:(VEEdge)edge atStart:(BOOL)atStart frame:(int)frame
{
  VEMoveStart m = edge.move;
  double along = VEEasedProgress(
    [self fadeAtFrame: frame in: atStart ? edge.seconds : 0.0
                  out: atStart ? 0.0 : edge.seconds]);
  m.x *= 1.0 - along;
  m.y *= 1.0 - along;
  m.width += (1.0 - m.width) * along;
  m.height += (1.0 - m.height) * along;
  m.rotationDegrees *= 1.0 - along;
  return m;
}

/* The size of the picture when it is fitted into the frame or covers it, as
 * parts of the frame. */
- (NSSize)shapeInFrame
{
  VEMediaAsset *asset = [_project assetWithID: _clip.assetID];
  if (_clip.isTitleClip || asset.width <= 0 || asset.height <= 0)
    return NSMakeSize(1.0, 1.0);
  double fit = [VEClip scaleOfPictureOfSize:
                         NSMakeSize(asset.width, asset.height)
                       inFrame: NSMakeSize(_format.width, _format.height)
                      covering: [_clip coversFrame]];
  return NSMakeSize(asset.width * fit / _format.width,
                    asset.height * fit / _format.height);
}

/* How much smaller a turned picture has to be so that all of it is still
 * in the frame, or how much larger so that it covers the frame. */
- (double)scaleToFitWhenTurned
{
  double radians = _clip.rotationDegrees * M_PI / 180.0;
  double c = fabs(cos(radians)), s = fabs(sin(radians));
  if (s < 1e-6)
    return 1.0;
  double frameWidth = _format.width, frameHeight = _format.height;
  NSSize shape = [self shapeInFrame];
  double width = frameWidth * shape.width;
  double height = frameHeight * shape.height;
  if ([_clip coversFrame])
    return MAX((frameWidth * c + frameHeight * s) / width,
               (frameWidth * s + frameHeight * c) / height);
  return MIN(frameWidth / (width * c + height * s),
             frameHeight / (width * s + height * c));
}

/* The motion presets: how far along, how large, how far to the right as
 * a part of the frame. A picture that is moved sideways is enlarged, so
 * that no edge of it comes into view. */
static void VEAutoMotion(VEAutoMotionPreset preset, double part,
                         double *scale, double *shift)
{
  const double zoom = 0.2, travel = 0.1;
  *scale = 1.0;
  *shift = 0.0;
  switch (preset)
    {
      case VEAutoMotionPresetNone:
        break;
      case VEAutoMotionPresetSlowZoomIn:
        *scale = 1.0 + zoom * part;
        break;
      case VEAutoMotionPresetSlowZoomOut:
        *scale = 1.0 + zoom * (1.0 - part);
        break;
      case VEAutoMotionPresetPanLeft:
        *scale = 1.0 + zoom;
        *shift = travel * (1.0 - 2.0 * part);
        break;
      case VEAutoMotionPresetPanRight:
        *scale = 1.0 + zoom;
        *shift = travel * (2.0 * part - 1.0);
        break;
      case VEAutoMotionPresetPanAndZoom:
        *scale = 1.0 + zoom + zoom * part;
        *shift = travel * (1.0 - 2.0 * part);
        break;
    }
}

- (BOOL)hasEffectSwitchedOn
{
  for (VEEffect *effect in _clip.effects)
    if (effect.enabled)
      return YES;
  return NO;
}

/* Where the picture is in the frame, how it is turned and how much of it
 * shows, all from the clip's settings, its keys and its motion preset
 * together. */
- (VEFilterSpec *)placement
{
  NSMutableIndexSet *bends = [self bendsOfKeyframes: @[
    _clip.scaleKeyframes, _clip.positionXKeyframes, _clip.positionYKeyframes,
    _clip.rotationKeyframes, _clip.opacityKeyframes ]];
  [self addBend: _heldFrom to: bends];

  double titleIn = 0.0, titleOut = 0.0;
  if (_clip.isTitleClip)
    {
      titleIn = [_clip.titlePayload[VETitleFadeInSecondsKey] doubleValue];
      titleOut = [_clip.titlePayload[VETitleFadeOutSecondsKey] doubleValue];
    }
  VEEdge arriving = [self edgeOf: _clip.transitionIn];
  VEEdge leaving = [self edgeOf: _clip.transitionOut];
  titleIn = MAX(titleIn, VESecondsOfKind(arriving, VEEdgeFade));
  titleOut = MAX(titleOut, VESecondsOfKind(leaving, VEEdgeFade));
  [self addBendsOfFadeIn: VESecondsOfKind(arriving, VEEdgeMove)
                     out: VESecondsOfKind(leaving, VEEdgeMove) to: bends];
  /* A squeeze changes the shape of the picture. The compositor would keep
   * it, so it is told the exact rectangle of the picture instead of one
   * that the picture is fitted into. One that covers the frame is larger
   * than that, and fitting it would leave a row empty where the numbers do
   * not come out even. */
  BOOL squeezed = arriving.move.width != arriving.move.height
                  || leaving.move.width != leaving.move.height;
  BOOL exact = squeezed || [_clip coversFrame];
  NSSize shape = exact ? [self shapeInFrame] : NSMakeSize(1.0, 1.0);
  double opacityIn = _clip.opacityFadeInDuration;
  double opacityOut = _clip.opacityFadeOutDuration;
  [self addBendsOfFadeIn: titleIn out: titleOut to: bends];
  [self addBendsOfFadeIn: opacityIn out: opacityOut to: bends];

  double fit = [self scaleToFitWhenTurned];
  int held = _heldFrom;
  NSString *rect = VEAnimation(bends, 5, ^(int frame, double *v) {
    frame = MIN(frame, held);
    double motionScale, motionShift;
    VEAutoMotion(_clip.autoMotionPreset,
                 (frame + _motionFrom) / (double)MAX(1, _motionLast),
                 &motionScale, &motionShift);
    double scale = [self valueOf: _clip.scaleKeyframes atFrame: frame
                         default: 1.0] * motionScale * fit;
    v[2] = _format.width * scale;
    v[3] = _format.height * scale;
    v[0] = (_format.width - v[2]) / 2.0 + motionShift * _format.width
           + _format.pixelScale * [self valueOf: _clip.positionXKeyframes
                                        atFrame: frame default: 0.0];
    v[1] = (_format.height - v[3]) / 2.0
           + _format.pixelScale * [self valueOf: _clip.positionYKeyframes
                                        atFrame: frame default: 0.0];
    v[0] += v[2] * (1.0 - shape.width) / 2.0;
    v[1] += v[3] * (1.0 - shape.height) / 2.0;
    v[2] *= shape.width;
    v[3] *= shape.height;
    for (int i = 0; i < 2; i++)
      {
        VEMoveStart m = [self moveOfEdge: i == 0 ? arriving : leaving
                                 atStart: i == 0 frame: frame];
        v[0] = m.x * _format.width + v[0] * m.width;
        v[1] = m.y * _format.height + v[1] * m.height;
        v[2] *= m.width;
        v[3] *= m.height;
      }
    v[4] = MAX(0.0, MIN(1.0,
             [self valueOf: _clip.opacityKeyframes atFrame: frame
                   default: _clip.opacity]))
           * [self fadeAtFrame: frame in: titleIn out: titleOut]
           * [self fadeAtFrame: frame in: opacityIn out: opacityOut];
  }, ^NSString *(const double *v) {
    return [NSString stringWithFormat: @"%@ %@ %@x%@ %@", VENum(v[0]),
                     VENum(v[1]), VENum(v[2]), VENum(v[3]), VENum(v[4])];
  });
  NSString *turn = VEAnimation(bends, 1, ^(int frame, double *v) {
    v[0] = _clip.rotationDegrees
           + [self valueOf: _clip.rotationKeyframes
                   atFrame: MIN(frame, held) default: 0.0]
           + [self moveOfEdge: arriving atStart: YES
                        frame: frame].rotationDegrees
           + [self moveOfEdge: leaving atStart: NO
                        frame: frame].rotationDegrees;
  }, ^NSString *(const double *v) { return VENum(v[0]); });

  NSString *untouched = [NSString stringWithFormat: @"0 0 %dx%d 1",
                                  _format.width, _format.height];
  BOOL turned = ![turn isEqualToString: @"0"];
  /* Effects measure the picture itself with this filter behind them and
   * the frame with its empty sides without, so any of them asks for it. */
  if (!turned && [rect isEqualToString: untouched]
      && arriving.kind == VEEdgeNone && leaving.kind == VEEdgeNone
      && ![self hasEffectSwitchedOn]
      && !_clip.flipHorizontal && !_clip.flipVertical)
    return nil;
  NSMutableDictionary *settings =
    [NSMutableDictionary dictionaryWithDictionary: @{ @"rect": rect }];
  if (exact)
    settings[@"distort"] = @"1";
  if (turned)
    {
      settings[@"rotation"] = turn;
      settings[@"rotate_center"] = @"1";
    }
  return [VEFilterSpec filterWithService: @"qtblend" settings: settings];
}

static BOOL VEEffectLacksItsFile(VEEffect *effect)
{
  return [[VEEffectCatalog definitionForEffectID: effect.effectID] needsFile]
    && ![[NSFileManager defaultManager]
          isReadableFileAtPath: effect.filePath ?: @""];
}

+ (NSArray<NSString *> *)unreadableEffectFilesOfClip:(VEClip *)clip
{
  NSMutableArray<NSString *> *names = [NSMutableArray array];
  for (VEEffect *effect in clip.effects)
    if (effect.enabled && VEEffectLacksItsFile(effect))
      [names addObject: [effect.filePath length] > 0
        ? [effect.filePath lastPathComponent]
        : [NSString stringWithFormat: _(@"%@ (no file was chosen)"),
             _([[VEEffectCatalog definitionForEffectID: effect.effectID]
                 label])]];
  return names;
}

static double VETitleMoveSeconds(NSDictionary *payload)
{
  return [payload[VETitleAnimationDurationKey] doubleValue];
}

/* Several lines that move are credits: they pass through the frame while
 * the clip lasts. A single one comes into its place and stays there. */
static BOOL VETitleRolls(NSDictionary *payload)
{
  NSString *text = payload[VETitleTextKey];
  return VETitleMoveSeconds(payload) > 0.0
    && [text isKindOfClass: [NSString class]]
    && [text rangeOfString: @"\n"].location != NSNotFound;
}

+ (NSSize)sizeOfTitlePayload:(NSDictionary *)payload
                      format:(VEFilmFormat)format
{
  NSSize frame = NSMakeSize(format.width, format.height);
  if (VETitleRolls(payload))
    frame.height = [VETitleRenderer heightOfTextInTitlePayload: payload
                                                     frameSize: frame
                                                    pixelScale:
                                                      format.pixelScale];
  return frame;
}

+ (NSDictionary *)titlePayloadToDraw:(VEClip *)clip
{
  if (VETitleMoveSeconds(clip.titlePayload) <= 0.0)
    return clip.titlePayload;
  NSMutableDictionary *payload =
    [NSMutableDictionary dictionaryWithDictionary: clip.titlePayload];
  /* A plate moves with the text, a background stands still. */
  if (![payload[VETitlePlateKey] boolValue])
    [payload removeObjectForKey: VETitleBackgroundColorHexKey];
  /* Both halves of a split title look the same but for these. */
  [payload removeObjectForKey: VETitleFadeInSecondsKey];
  [payload removeObjectForKey: VETitleFadeOutSecondsKey];
  return payload;
}

- (NSString *)pathOfTitle
{
  double seconds = VETitleMoveSeconds(_clip.titlePayload);
  if (!_clip.isTitleClip || seconds <= 0.0)
    return nil;
  NSSize text =
    [VEClipFilters sizeOfTitlePayload:
                     [VEClipFilters titlePayloadToDraw: _clip]
                               format: _format];
  BOOL rolls = VETitleRolls(_clip.titlePayload);
  int arrived = rolls
    ? _motionLast : MIN(VEFrameForSeconds(seconds, _format.fps), _motionLast);
  double end = rolls ? -text.height : 0.0;
  NSMutableIndexSet *bends = [self bendsOfKeyframes: @[]];
  [self addBend: arrived - _motionFrom to: bends];
  return VEAnimation(bends, 1, ^(int frame, double *v) {
    double part = MIN(1.0, (frame + _motionFrom) / (double)MAX(1, arrived));
    v[0] = _format.height + (end - _format.height) * part;
  }, ^(const double *v) {
    return [NSString stringWithFormat: @"0 %@ %dx%d 1", VENum(v[0]),
                     (int)text.width, (int)text.height];
  });
}

- (NSArray<VEFilterSpec *> *)pictureFilters:(NSError **)error
{
  NSMutableArray<VEFilterSpec *> *filters = [NSMutableArray array];
  if (_clip.stabilizationEnabled && !_clip.isTitleClip)
    [filters addObject: [VEFilterSpec filterWithService: @"deshake"
                                               settings: @{}]];

  for (NSUInteger i = 0; i < [_clip.effects count]; i++)
    {
      VEEffect *effect = _clip.effects[i];
      if (!effect.enabled || VEEffectLacksItsFile(effect))
        continue;
      if ([effect.effectID isEqualToString: @"clicks"])
        {
          /* Counted from the clip's first frame, as the times in the file. */
          if (_clickRings[@(i)] != nil)
            [filters addObject:
              [VEFilterSpec filterWithService: @"avfilter.subtitles"
                settings: @{ @"av.filename": _clickRings[@(i)],
                             @"position": @"filter" }]];
          continue;
        }
      VEFilterSpec *filter = [VEClipFilters filterForEffect: effect
                                                     format: _format
                                                      error: error];
      if (filter == nil)
        return nil;
      if ([effect.effectID isEqualToString: @"mosaic"])
        {
          /* The viewer has to know when a proxy stands in for the media. */
          NSMutableDictionary *settings =
            [NSMutableDictionary dictionaryWithDictionary: filter.settings];
          settings[@"_media_height"] = [NSString stringWithFormat: @"%d",
            [_project assetWithID: _clip.assetID].height];
          filter = [VEFilterSpec filterWithService: filter.service
                                          settings: settings];
        }
      [filters addObject: filter];
    }

  if (_clip.flipHorizontal || _clip.flipVertical)
    {
      /* A rectangle that is counted backwards mirrors what is drawn into
       * it, with its transparency. */
      int w = _format.width, h = _format.height;
      BOOL across = _clip.flipHorizontal, down = _clip.flipVertical;
      [filters addObject: [VEFilterSpec filterWithService: @"qtblend"
        settings: @{
          @"distort": @"1",
          @"rect": [NSString stringWithFormat: @"%d %d %dx%d 1",
                             across ? w : 0, down ? h : 0,
                             across ? -w : w, down ? -h : h] }]];
    }

  [filters addObjectsFromArray:
    [self filtersOfEdge: [self edgeOf: _clip.transitionIn] atStart: YES]];
  [filters addObjectsFromArray:
    [self filtersOfEdge: [self edgeOf: _clip.transitionOut] atStart: NO]];
  VEFilterSpec *placement = [self placement];
  if (placement != nil)
    [filters addObject: placement];
  return filters;
}

#pragma mark - Sound

/* The clips that this one has to make room for (SPEC 20). */
- (NSArray<VEClip *> *)clipsThatDuck
{
  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  if (_clip.duckingEffect.isEnabled)
    return clips;
  for (VETrack *track in _project.timeline.tracks)
    if (!track.muted)
      for (VEClip *other in track.clips)
        if (other != _clip && other.duckingEffect.isEnabled
            && other.timelineStart < _clip.timelineEnd
            && other.timelineEnd > _clip.timelineStart)
          [clips addObject: other];
  return clips;
}

/* How loud the clip is under another one: down within the transition from
 * where that one starts, and up again until it ends. */
- (double)levelUnder:(VEClip *)other atFrame:(int)frame
{
  double time = _clip.timelineStart + [self secondsAtFrame: frame];
  double inside = MIN(time - other.timelineStart, other.timelineEnd - time);
  if (inside <= 0.0)
    return 1.0;
  double transition = MAX(other.duckingEffect.transitionDuration, 1e-6);
  double reduction = MAX(0.0, MIN(1.0, other.duckingEffect.reduction));
  return 1.0 - reduction * MIN(1.0, inside / transition);
}

- (NSArray<VEFilterSpec *> *)soundFilters
{
  /* Silence is silence, whatever else is set. */
  if (_clip.muted)
    return @[ [VEFilterSpec filterWithService: @"volume"
                                     settings: @{ @"gain": @"0" }] ];

  NSMutableArray<VEFilterSpec *> *filters = [NSMutableArray array];
  /* One channel is spread to both speakers 3 dB lower, and would leave the
   * film quieter than it came. Surround sound is mixed down in the format
   * that the first filter asks for: as whole numbers, which the export
   * takes otherwise, FFmpeg makes it 8 dB quieter to be sure that it fits;
   * as fractions it stays as loud as it is, and the film's limiter takes
   * care of the peaks. */
  int channels = [_project assetWithID: _clip.assetID].audioChannels;
  if (channels == 1 || channels > 2)
    [filters addObject: [VEFilterSpec filterWithService: @"volume" settings:
      @{ @"gain": channels == 1 ? VENum(sqrt(2.0)) : @"1" }]];
  if (fabs(_clip.audioGain - 1.0) > 1e-9)
    [filters addObject:
      [VEFilterSpec filterWithService: @"volume"
                             settings: @{ @"gain": VENum(_clip.audioGain) }]];
  for (VEAudioEffect *effect in _clip.audioEffects)
    if (effect.enabled)
      [filters addObject: [VEClipFilters filterForAudioEffect: effect]];

  NSMutableIndexSet *bends =
    [self bendsOfKeyframes: @[ _clip.volumeKeyframes ]];
  double fadeIn =
    MAX(_clip.fadeInSeconds, [self edgeOf: _clip.transitionIn].seconds);
  double fadeOut =
    MAX(_clip.fadeOutSeconds, [self edgeOf: _clip.transitionOut].seconds);
  [self addBendsOfFadeIn: fadeIn out: fadeOut to: bends];
  NSArray<VEClip *> *above = [self clipsThatDuck];
  for (VEClip *other in above)
    {
      double transition = other.duckingEffect.transitionDuration;
      for (NSNumber *time in @[ @(other.timelineStart),
                                @(other.timelineStart + transition),
                                @(other.timelineEnd - transition),
                                @(other.timelineEnd) ])
        [self addBend: VEFrameForSeconds([time doubleValue]
                                         - _clip.timelineStart, _format.fps)
                   to: bends];
    }

  double (^levelAt)(int) = ^double(int frame) {
    double level =
      MAX(0.0, [self valueOf: _clip.volumeKeyframes atFrame: frame
                     default: _clip.volume])
      * [self fadeAtFrame: frame in: fadeIn out: fadeOut];
    for (VEClip *other in above)
      level *= [self levelUnder: other atFrame: frame];
    return level;
  };
  NSString *level = VEAnimation(bends, 1, ^(int frame, double *v) {
    v[0] = VEDecibels(levelAt(frame));
  }, ^NSString *(const double *v) { return VENum(v[0]); });

  /* A level that does not change is given as a factor, where nothing is
   * exactly nothing. */
  if ([level rangeOfString: @"="].location != NSNotFound)
    [filters addObject: [VEFilterSpec filterWithService: @"volume"
                                               settings: @{ @"level": level }]];
  else if (fabs(levelAt(0) - 1.0) > 1e-9)
    [filters addObject:
      [VEFilterSpec filterWithService: @"volume"
                             settings: @{ @"gain": VENum(levelAt(0)) }]];
  return filters;
}

@end
