/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClipWaveform.h"
#import "VEClip.h"
#import "VEAudioEffect.h"
#import "VEKeyframes.h"
#import "VEWaveformStore.h"

/* What is quieter than this is not to be seen. */
static const double kFloor = -60.0;

double VEWaveformHeight(double level)
{
  if (level <= 0.0)
    return 0.0;
  double part = 1.0 - 20.0 * log10(level) / kFloor;
  part = MAX(0.0, MIN(1.0, part));
  /* Not quite decibels: the noise of a room stays low, and pauses remain
   * something that can be seen. */
  return pow(part, 1.5);
}

/* What MLT's dynamic_loudness does with its default numbers: the loudness
 * of the last three seconds decides about the gain, which is there at once
 * at the beginning and changes by three decibels per second after that. */
static const double kStep = 0.1;
static const double kWindow = 3.0;
static const double kMostGain = 15.0;
static const double kGainPerSecond = 3.0;
/* Between the mean of the squared peaks and the loudness of the same
 * sound: 1 for a tone, 5 for noise, measured. */
static const double kPeakAboveLoudness = 3.0;
/* Pauses do not count (the lower gate of EBU R 128). */
static const double kSilence = -70.0;

@implementation VEClipWaveform
{
  VEClip *_clip;
  VEPeaks *_peaks;
  double _gain;
  double *_normalizing;
  NSUInteger _steps;
}

- (instancetype)initWithClip:(VEClip *)clip peaks:(VEPeaks *)peaks
{
  self = [super init];
  if (self)
    {
      _clip = [clip retain];
      _peaks = [peaks retain];
      _gain = clip.audioGain;
      for (VEAudioEffect *effect in clip.audioEffects)
        if (effect.enabled && effect.effectType == VEAudioEffectTypeNormalize)
          [self normalizeTo: [[effect params][@"target"] doubleValue]];
    }
  return self;
}

- (void)dealloc
{
  free(_normalizing);
  [_peaks release];
  [_clip release];
  [super dealloc];
}

/* The loudest peak between two times of the file, -1 behind its end. */
- (double)peakFrom:(double)start to:(double)end
{
  double rate = _peaks.rate;
  NSInteger count = (NSInteger)_peaks.count;
  NSInteger first = MAX(0, (NSInteger)(MIN(start, end) * rate));
  NSInteger last = MAX(first, (NSInteger)ceil(MAX(start, end) * rate) - 1);
  if (first >= count)
    return -1.0;
  double peak = 0.0;
  for (NSInteger i = first; i <= last && i < count; i++)
    peak = MAX(peak, [_peaks valueAtIndex: (NSUInteger)i]);
  return peak;
}

- (void)normalizeTo:(double)target
{
  double length = _clip.timelineEnd - _clip.timelineStart;
  if (length <= 0.0)
    return;
  double *before = _normalizing;
  NSUInteger steps = (NSUInteger)ceil(length / kStep);
  double *gains = malloc(steps * sizeof(double));
  double *power = malloc(steps * sizeof(double));
  NSUInteger window = (NSUInteger)(kWindow / kStep);
  double sum = 0.0;
  double gain = 0.0;
  BOOL began = NO;
  for (NSUInteger i = 0; i < steps; i++)
    {
      double time = _clip.timelineStart + i * kStep;
      double peak = [self peakFrom: [_clip sourceTimeAtTimelineTime: time]
                                to: [_clip sourceTimeAtTimelineTime:
                                             time + kStep]];
      peak = MAX(0.0, peak) * _gain * (before != NULL ? before[i] : 1.0);
      power[i] = peak * peak;
      sum += power[i];
      if (i >= window)
        sum -= power[i - window];
      double mean = MAX(0.0, sum) / MIN(i + 1, window);
      double loudness = 10.0 * log10(MAX(mean, 1e-12)) - kPeakAboveLoudness;
      if (loudness > kSilence)
        {
          double wanted = MAX(-kMostGain, MIN(kMostGain, target - loudness));
          double most = began ? kGainPerSecond * kStep : HUGE_VAL;
          gain += MAX(-most, MIN(most, wanted - gain));
          began = YES;
        }
      gains[i] = (before != NULL ? before[i] : 1.0) * pow(10.0, gain / 20.0);
    }
  free(power);
  free(before);
  _normalizing = gains;
  _steps = steps;
}

- (double)levelFrom:(double)start to:(double)end
{
  double level = [self peakFrom: [_clip sourceTimeAtTimelineTime: start]
                             to: [_clip sourceTimeAtTimelineTime: end]];
  if (level < 0.0)
    return level;
  double time = MAX(0.0, (start + end) / 2.0 - _clip.timelineStart);
  double left = MAX(0.0, _clip.timelineEnd - _clip.timelineStart - time);
  level *= _gain;
  if (_steps > 0)
    level *= _normalizing[MIN(_steps - 1, (NSUInteger)(time / kStep))];
  level *= _clip.volumeKeyframes.isEmpty
    ? _clip.volume : [_clip.volumeKeyframes valueAtTime: time];
  if (_clip.fadeInSeconds > 0.0)
    level *= MIN(1.0, time / _clip.fadeInSeconds);
  if (_clip.fadeOutSeconds > 0.0)
    level *= MIN(1.0, left / _clip.fadeOutSeconds);
  return MAX(0.0, level);
}

@end
