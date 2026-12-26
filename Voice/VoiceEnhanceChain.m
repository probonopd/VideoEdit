/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VoiceEnhanceChain.h"
#import "VoiceEnhanceSettings.h"

const int VoiceEnhanceSampleRate = 48000;

/* The noise reduction hands out its sound one block late. */
static const int kNoiseReductionDelay = 480;
/* The spectral subtraction hands out its sound this much later. */
static const int kSpectralDelay = 1200;
/* The expander hears a word this many milliseconds before it comes, and
 * is open when it begins. */
static const int kExpanderAhead = 30;

static const double kTargetLoudness = -16.0;
static const double kHighestGain = 20.0;
/* What the first stages leave to be added, give or take 3 dB, for sound that
 * cannot be measured first. */
static const double kLiveGain = 6.0;
/* Below this there is no voice, only what the electronics make. */
static const double kSilence = -60.0;
/* Channels whose difference lies this many dB below the sound itself are
 * the same but for the losses of a codec. */
static const double kNoDifference = 30.0;

/* What the presets differ in. */
typedef struct
{
  double spectralReduction; // dB the steady noise is lowered by
  double noiseMix;          // 1: the original is not heard at all
  double expanderRange;     // dB the pauses are lowered by
  double levelerGain;       // factor, the most a quiet part is raised by
  double compressorRatio;
  double compressorThreshold;
  double deEsserRatio;
} VoiceEnhanceNumbers;

static const VoiceEnhanceNumbers kNumbers[] = {
  { 12.0, 0.90, -12.0,  4.0, 2.0, -18.0, 2.0 },
  { 18.0, 0.95, -15.0,  6.0, 2.0, -20.0, 3.0 },
  { 24.0, 1.00, -18.0, 10.0, 3.0, -20.0, 4.0 }
};

/* Always with a point, whatever the locale. */
static NSString *Number(double value)
{
  long long thousandths = llround(fabs(value) * 1000.0);
  return [NSString stringWithFormat: @"%@%lld.%03lld",
                   value < 0.0 && thousandths > 0 ? @"-" : @"",
                   thousandths / 1000, thousandths % 1000];
}

@implementation VoiceEnhanceChain

/* Read twice by ffmpeg: once when the graph is taken apart into filters,
 * once when a filter's options are. */
+ (NSString *)escapedValue:(NSString *)value
{
  for (NSString *special in @[ @"\\", @"'", @":" ])
    value = [value stringByReplacingOccurrencesOfString: special
                withString: [@"\\" stringByAppendingString: special]];
  for (NSString *special in @[ @"\\", @"'", @"[", @"]", @",", @";" ])
    value = [value stringByReplacingOccurrencesOfString: special
                withString: [@"\\" stringByAppendingString: special]];
  return value;
}

/* Shifts the sound to where it was, for a filter that comes out late. */
+ (NSString *)filterToTakeBack:(int)samples
{
  return [NSString stringWithFormat:
    @"atrim=start_sample=%d,asetpts=PTS-%d/SR/TB", samples, samples];
}

/* Everything but loudness and limiter. The noise goes first, because every
 * later stage would raise it. */
+ (NSArray<NSString *> *)filtersForSettings:(VoiceEnhanceSettings *)settings
                                  modelPath:(NSString *)modelPath
{
  VoiceEnhanceNumbers numbers = kNumbers[settings.preset];
  NSMutableArray<NSString *> *filters = [NSMutableArray array];

  if ([settings isStageOn: VoiceEnhanceStageHighPass])
    [filters addObject: @"highpass=f=80"];

  if ([settings isStageOn: VoiceEnhanceStageNoiseReduction])
    {
      if ([modelPath length] == 0)
        [NSException raise: NSInvalidArgumentException
                    format: @"Noise reduction needs the path of a model"];
      /* The network leaves a steady hiss under the voice, which the later
       * gain makes loud; spectral subtraction takes most of it first. A
       * voice has little above 12 kHz, a cheap microphone much noise. */
      [filters addObject: @"lowpass=f=12000"];
      [filters addObject:
        [NSString stringWithFormat: @"apad=pad_len=%d", kSpectralDelay]];
      [filters addObject:
        [NSString stringWithFormat: @"afftdn=nr=%@:nf=-52:tn=1",
                  Number(numbers.spectralReduction)]];
      [filters addObject: [self filterToTakeBack: kSpectralDelay]];
      [filters addObject:
        [NSString stringWithFormat: @"apad=pad_len=%d", kNoiseReductionDelay]];
      [filters addObject:
        [NSString stringWithFormat: @"arnndn=m=%@:mix=%@",
                  [self escapedValue: modelPath], Number(numbers.noiseMix)]];
      [filters addObject: [self filterToTakeBack: kNoiseReductionDelay]];
    }

  if ([settings isStageOn: VoiceEnhanceStageExpander])
    {
      /* The sound waits while the same sound already moves the gate. */
      [filters addObject:
        [NSString stringWithFormat:
          @"asplit[ve_key][ve_main];"
          @"[ve_main]adelay=%d:all=1[ve_late];"
          @"[ve_key]apad=pad_dur=%dms[ve_long];"
          @"[ve_late][ve_long]sidechaingate=threshold=-50dB:ratio=2:"
          @"range=%@dB:attack=8:release=250",
          kExpanderAhead, kExpanderAhead, Number(numbers.expanderRange)]];
      [filters addObject:
        [self filterToTakeBack:
                kExpanderAhead * VoiceEnhanceSampleRate / 1000]];
    }

  if ([settings isStageOn: VoiceEnhanceStageLeveler])
    [filters addObject:
      [NSString stringWithFormat: @"dynaudnorm=f=300:g=15:m=%@:t=0.02",
                Number(numbers.levelerGain)]];

  if ([settings isStageOn: VoiceEnhanceStageCompressor])
    [filters addObject:
      [NSString stringWithFormat:
        @"acompressor=threshold=%@dB:ratio=%@:attack=8:release=180:knee=6",
        Number(numbers.compressorThreshold), Number(numbers.compressorRatio)]];

  /* A compressor for the high part alone. ffmpeg has a deesser as well;
   * version 7.1 changes nothing measurable at any of its settings. */
  if ([settings isStageOn: VoiceEnhanceStageDeEsser])
    [filters addObject:
      [NSString stringWithFormat:
        @"acrossover=split=5000:order=4th[ve_low][ve_high];"
        @"[ve_high]acompressor=threshold=-34dB:ratio=%@:attack=1:"
        @"release=60:knee=4[ve_soft];"
        @"[ve_low][ve_soft]amix=inputs=2:normalize=0",
        Number(numbers.deEsserRatio)]];
  return filters;
}

+ (NSString *)limiter
{
  return @"alimiter=limit=-1.5dB:level=0:latency=1";
}

/* The arguments around a filter graph that every pass has. */
+ (NSArray<NSString *> *)argumentsWithInput:(NSString *)input
                                      graph:(NSString *)graph
                                      codec:(NSString *)codec
                                 outputPath:(NSString *)output
{
  return @[ @"-hide_banner", @"-nostdin", @"-nostats", @"-v", @"info",
            @"-progress", @"pipe:2", @"-y", @"-i", input,
            @"-filter_complex", graph, @"-map", @"[ve_out]",
            @"-c:a", codec, @"-rf64", @"auto", @"-f", @"wav", output ];
}

/* One or two channels at the rate of the noise reduction. A gap in the
 * times of the recording becomes silence, and a sound that begins later
 * than the file does gets silence in front. */
+ (NSArray<NSString *> *)argumentsToRead:(NSString *)input
                             streamIndex:(NSInteger)streamIndex
                              outputPath:(NSString *)output
{
  /* Without the second aresample the wish for two channels would reach
   * back to the sound itself. */
  NSString *graph = [NSString stringWithFormat:
    @"[0:a:%ld]aresample=%d:async=1:first_pts=0,"
    @"aformat=channel_layouts=mono|stereo,asplit[ve_out][ve_look];"
    @"[ve_look]aresample=%d,aformat=channel_layouts=stereo,"
    @"asplit[ve_left][ve_both];"
    @"[ve_left]pan=mono|c0=c0,volumedetect@sound[ve_sound];"
    @"[ve_both]pan=mono|c0=c0-c1,volumedetect@difference[ve_difference]",
    (long)streamIndex, VoiceEnhanceSampleRate, VoiceEnhanceSampleRate];
  return [[self argumentsWithInput: input graph: graph codec: @"pcm_f32le"
                        outputPath: output]
    arrayByAddingObjectsFromArray:
      @[ @"-map", @"[ve_sound]", @"-map", @"[ve_difference]",
         @"-f", @"null", @"-" ]];
}

+ (NSArray<NSString *> *)argumentsToProcess:(NSString *)input
                                measurement:(VoiceEnhanceMeasurement)measurement
                                   settings:(VoiceEnhanceSettings *)settings
                                  modelPath:(NSString *)modelPath
                                 outputPath:(NSString *)output
{
  NSMutableArray<NSString *> *filters = [NSMutableArray array];
  if (measurement.sidesAreEqual)
    [filters addObject: @"pan=mono|c0=c0"];
  [filters addObjectsFromArray: [self filtersForSettings: settings
                                               modelPath: modelPath]];
  /* It only listens and lets the sound pass. */
  /* One channel is heard from two loudspeakers, which makes it 3 dB louder
   * than the plain measurement says. */
  [filters addObject: @"ebur128=framelog=verbose:dualmono=true"];
  NSString *graph = [NSString stringWithFormat: @"[0:a]%@[ve_out]",
                              [filters componentsJoinedByString: @","]];
  return [self argumentsWithInput: input graph: graph codec: @"pcm_f32le"
                       outputPath: output];
}

+ (double)gainForMeasurement:(VoiceEnhanceMeasurement)measurement
                    settings:(VoiceEnhanceSettings *)settings
{
  if (![settings isStageOn: VoiceEnhanceStageLoudness]
      || measurement.loudness < kSilence)
    return 0.0;
  return MIN(kTargetLoudness - measurement.loudness, kHighestGain);
}

+ (NSArray<NSString *> *)argumentsToFinish:(NSString *)input
                               measurement:(VoiceEnhanceMeasurement)measurement
                                  settings:(VoiceEnhanceSettings *)settings
                              alwaysStereo:(BOOL)alwaysStereo
                                outputPath:(NSString *)output
{
  NSMutableArray<NSString *> *filters = [NSMutableArray arrayWithObject:
    [NSString stringWithFormat: @"volume=%@dB:precision=float",
              Number([self gainForMeasurement: measurement
                                     settings: settings])]];
  if ([settings isStageOn: VoiceEnhanceStageLimiter])
    [filters addObject: [self limiter]];
  /* Some filters work in blocks and round the length up. */
  [filters addObject:
    [NSString stringWithFormat: @"atrim=end_sample=%lld",
              measurement.sampleCount]];
  if (alwaysStereo && measurement.sidesAreEqual)
    [filters addObject: @"pan=stereo|c0=c0|c1=c0"];
  NSString *graph = [NSString stringWithFormat: @"[0:a]%@[ve_out]",
                              [filters componentsJoinedByString: @","]];
  return [self argumentsWithInput: input graph: graph codec: @"pcm_s16le"
                       outputPath: output];
}

/* The text behind the last place where the name stands. */
+ (NSScanner *)scannerIn:(NSString *)text behind:(NSString *)name
{
  NSRange found = [text rangeOfString: name options: NSBackwardsSearch];
  if (found.location == NSNotFound)
    return nil;
  return [NSScanner scannerWithString:
           [text substringFromIndex: NSMaxRange(found)]];
}

/* "[volumedetect@sound @ 0x55d0] mean_volume: -20.7 dB" */
+ (BOOL)readMeanVolume:(double *)volume
             ofChannel:(NSString *)channel
              fromText:(NSString *)text
{
  for (NSString *line in [text componentsSeparatedByString: @"\n"])
    if ([line rangeOfString: channel].location != NSNotFound
        && [[self scannerIn: line behind: @"mean_volume:"] scanDouble: volume])
      return YES;
  return NO;
}

+ (BOOL)readSamplesInto:(VoiceEnhanceMeasurement *)measurement
               fromText:(NSString *)text
{
  double sound = 0.0, difference = 0.0;
  if (![[self scannerIn: text behind: @"n_samples:"]
         scanLongLong: &measurement->sampleCount])
    return NO;
  if (measurement->sampleCount > 0
      && !([self readMeanVolume: &sound ofChannel: @"@sound" fromText: text]
           && [self readMeanVolume: &difference ofChannel: @"@difference"
                          fromText: text]))
    return NO;
  measurement->sidesAreEqual = difference < sound - kNoDifference;
  return YES;
}

+ (BOOL)readLoudnessInto:(VoiceEnhanceMeasurement *)measurement
                fromText:(NSString *)text
{
  return [[self scannerIn: text behind: @"Integrated loudness:\n    I:"]
           scanDouble: &measurement->loudness];
}

+ (NSString *)liveFilterForSettings:(VoiceEnhanceSettings *)settings
                          modelPath:(NSString *)modelPath
{
  NSMutableArray<NSString *> *filters =
    [NSMutableArray arrayWithObject:
      [NSString stringWithFormat:
        @"aresample=%d,aformat=sample_fmts=fltp:channel_layouts=mono|stereo",
        VoiceEnhanceSampleRate]];
  [filters addObjectsFromArray: [self filtersForSettings: settings
                                               modelPath: modelPath]];
  if ([settings isStageOn: VoiceEnhanceStageLoudness])
    [filters addObject: [NSString stringWithFormat: @"volume=%@dB",
                                  Number(kLiveGain)]];
  if ([settings isStageOn: VoiceEnhanceStageLimiter])
    [filters addObject: [self limiter]];
  return [filters componentsJoinedByString: @","];
}

@end
