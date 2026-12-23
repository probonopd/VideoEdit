/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEColorSample.h"

#include <math.h>

#import "VEClip.h"
#import "VEEffect.h"
#import "VEKeyframes.h"
#import "VEMediaAsset.h"
#import "VEMLTEngine.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VETrack.h"

enum { kPlaces = 9 };

/* How far a match may go. Beyond that two pictures have too little to do
 * with each other, and only noise would be made visible. */
static const double kMostLift = 0.3;
static const double kLeastGamma = 0.5, kMostGamma = 2.0;
static const double kMostGain = 3.0;

static NSString *Channel(NSString *band, int channel)
{
  return [NSString stringWithFormat: @"%@-%c", band, "rgb"[channel]];
}

/* What the grade makes of a value before its gain. */
static double Lifted(double value, double lift, double gamma)
{
  double v = pow(value, 1.0 / 2.2);
  return pow(MAX(0.0, v + lift * (1.0 - v)), 2.2 / gamma);
}

@implementation VEColorSample
{
  double _counts[3][256];
  double _pixels;
}

- (void)addPicture:(NSBitmapImageRep *)picture area:(NSRect)area
{
  NSInteger wide = [picture pixelsWide], high = [picture pixelsHigh];
  NSInteger each = [picture samplesPerPixel];
  NSInteger left = MAX(0, (NSInteger)floor(NSMinX(area) * wide));
  NSInteger top = MAX(0, (NSInteger)floor(NSMinY(area) * high));
  NSInteger right = MIN(wide, (NSInteger)ceil(NSMaxX(area) * wide));
  NSInteger bottom = MIN(high, (NSInteger)ceil(NSMaxY(area) * high));
  for (NSInteger y = top; y < bottom; y++)
    {
      const unsigned char *row =
        [picture bitmapData] + y * [picture bytesPerRow];
      for (NSInteger x = left; x < right; x++)
        {
          for (int c = 0; c < 3; c++)
            _counts[c][row[x * each + c]]++;
          _pixels++;
        }
    }
}

- (double)valueBelowWhichIs:(double)part inChannel:(int)channel
{
  double seen = 0.0;
  for (int value = 0; value < 256; value++)
    {
      double here = _counts[channel][value];
      if (here > 0.0 && seen + here >= part * _pixels)
        return value / 255.0;
      seen += here;
    }
  return 1.0;
}

- (double)meanOfChannel:(int)channel
{
  double sum = 0.0;
  for (int value = 0; value < 256; value++)
    sum += value * _counts[channel][value];
  return _pixels > 0.0 ? sum / _pixels / 255.0 : 0.0;
}

#pragma mark - Clips

+ (VEColorSample *)sampleOfClip:(VEClip *)clip
                      inProject:(VEProject *)project
                   withoutGrade:(BOOL)withoutGrade
{
  double length = [clip timelineDuration];
  return [self sampleOfClip: clip inProject: project
                      times: @[ @(length * 0.2), @(length * 0.5),
                                @(length * 0.8) ]
                       area: NSMakeRect(0.0, 0.0, 1.0, 1.0)
               withoutGrade: withoutGrade];
}

+ (VEColorSample *)sampleOfClip:(VEClip *)clip
                      inProject:(VEProject *)project
                          times:(NSArray<NSNumber *> *)times
                           area:(NSRect)area
                   withoutGrade:(BOOL)withoutGrade
{
  VEMediaAsset *asset = [project assetWithID: clip.assetID];
  if (asset.width <= 0 || asset.height <= 0)
    return nil;

  /* A film of this clip alone, in the shape of its picture. */
  VEProject *film = [[VEProject new] autorelease];
  double size = 320.0 / MAX(asset.width, asset.height);
  film.settings.fps = project.settings.fps;
  film.settings.width = MAX(16, (int)round(asset.width * size / 2.0) * 2);
  film.settings.height = MAX(16, (int)round(asset.height * size / 2.0) * 2);
  [film addAsset: asset];
  VEClip *alone = [[clip copy] autorelease];
  alone.timelineStart = 0.0;
  alone.muted = YES;
  alone.opacity = 1.0;
  alone.opacityFadeInDuration = alone.opacityFadeOutDuration = 0.0;
  alone.transitionIn = alone.transitionOut = nil;
  alone.autoMotionPreset = VEAutoMotionPresetNone;
  alone.rotationDegrees = 0.0;
  alone.flipHorizontal = alone.flipVertical = NO;
  alone.fillsFrame = NO;
  alone.enhancesVoice = NO;
  for (VEKeyframes *track in [alone allKeyframeTracks])
    for (NSNumber *time in [track keyTimes])
      [track removeValueAtTime: [time doubleValue]];
  /* What leaves a part of the picture empty has no color. */
  NSArray *emptying = @[ @"crop", @"resize", @"mask", @"opacity" ];
  for (NSUInteger i = [alone.effects count]; i-- > 0;)
    if ([emptying containsObject: alone.effects[i].effectID]
        || (withoutGrade
            && [alone.effects[i].effectID isEqualToString: @"grade"]))
      [alone.effects removeObjectAtIndex: i];
  [film.timeline appendClipsToMain: @[ alone ]];

  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine setPreviewSize: NSMakeSize(film.settings.width,
                                     film.settings.height)];
  if (![engine synchronizeWithProject: film error: NULL]
      || [[engine clipIDsWithoutMedia] count] > 0)
    return nil;
  VEColorSample *sample = [[self new] autorelease];
  for (NSNumber *time in times)
    {
      NSImage *image = [engine renderFrameAtTime: [time doubleValue]];
      for (NSImageRep *rep in [image representations])
        if ([rep isKindOfClass: [NSBitmapImageRep class]])
          [sample addPicture: (NSBitmapImageRep *)rep area: area];
    }
  return sample->_pixels > 0.0 ? sample : nil;
}

#pragma mark - Grades

/* The error of the best gain for a lift and a gamma, and that gain. */
static double ErrorOf(const double *from, const double *to, double lift,
                      double gamma, double *gain)
{
  double product = 0.0, square = 0.0;
  double values[kPlaces];
  for (int i = 0; i < kPlaces; i++)
    {
      values[i] = Lifted(from[i], lift, gamma);
      product += values[i] * to[i];
      square += values[i] * values[i];
    }
  double most = pow(kMostGain, 1.0 / gamma);
  double factor = square > 0.0 ? MIN(most, product / square) : 1.0;
  double error = 0.0;
  for (int i = 0; i < kPlaces; i++)
    {
      double missing = MIN(1.0, values[i] * factor) - to[i];
      error += missing * missing;
    }
  *gain = pow(factor, gamma);
  /* Of two that are as good, the one that does less. */
  return error + 1e-5 * (lift * lift + log(gamma) * log(gamma));
}

- (NSDictionary<NSString *, NSNumber *> *)gradeToMatch:(VEColorSample *)other
{
  enum { kSteps = 6 };
  NSMutableDictionary *grade = [NSMutableDictionary dictionary];
  for (int c = 0; c < 3; c++)
    {
      double from[kPlaces], to[kPlaces];
      for (int i = 0; i < kPlaces; i++)
        {
          double part = 0.04 + 0.92 * i / (kPlaces - 1);
          from[i] = [self valueBelowWhichIs: part inChannel: c];
          to[i] = [other valueBelowWhichIs: part inChannel: c];
        }
      /* A grid around the best so far that gets finer each time. */
      double bestLift = 0.0, bestGamma = 0.0, bestGain = 1.0;
      double best = ErrorOf(from, to, 0.0, 1.0, &bestGain);
      double lifts = kMostLift, gammas = log(kMostGamma);
      for (int round = 0; round < 7; round++)
        {
          double lift0 = bestLift, gamma0 = bestGamma;
          for (int i = -kSteps; i <= kSteps; i++)
            for (int j = -kSteps; j <= kSteps; j++)
              {
                double lift = lift0 + lifts * i / kSteps;
                double gamma = exp(gamma0 + gammas * j / kSteps), gain;
                if (fabs(lift) > kMostLift || gamma < kLeastGamma
                    || gamma > kMostGamma)
                  continue;
                double error = ErrorOf(from, to, lift, gamma, &gain);
                if (error < best)
                  {
                    best = error;
                    bestLift = lift;
                    bestGamma = log(gamma);
                    bestGain = gain;
                  }
              }
          lifts /= 2.5;
          gammas /= 2.5;
        }
      grade[Channel(@"lift", c)] = @(bestLift);
      grade[Channel(@"gamma", c)] = @(exp(bestGamma));
      grade[Channel(@"gain", c)] = @(bestGain);
    }
  return grade;
}

- (NSDictionary<NSString *, NSNumber *> *)gainsToNeutralFromGrade:
                                  (NSDictionary<NSString *, NSNumber *> *)grade
{
  double mean[3];
  for (int c = 0; c < 3; c++)
    {
      mean[c] = [self meanOfChannel: c];
      if (mean[c] < 0.04 || mean[c] > 0.985)
        return nil;
    }
  double light = 0.2126 * mean[0] + 0.7152 * mean[1] + 0.0722 * mean[2];
  NSMutableDictionary *gains = [NSMutableDictionary dictionary];
  for (int c = 0; c < 3; c++)
    {
      double gamma = [grade[Channel(@"gamma", c)] ?: @1.0 doubleValue];
      double gain = [grade[Channel(@"gain", c)] ?: @1.0 doubleValue];
      gains[Channel(@"gain", c)] =
        @(MIN(kMostGain, gain * pow(light / mean[c], gamma)));
    }
  return gains;
}

@end
