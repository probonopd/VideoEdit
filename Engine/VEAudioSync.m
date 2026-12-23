/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAudioSync.h"
#import "VEToolLocator.h"
#import "NSTask+VELaunch.h"
#import <fftw3.h>

NSString * const VEAudioSyncErrorDomain = @"VEAudioSyncErrorDomain";

@implementation VEAudioSync

+ (NSData *)monoSamplesOfFile:(NSString *)path
                         from:(double)start
                     duration:(double)duration
                   sampleRate:(double)rate
                        error:(NSError **)error
{
  NSString *ffmpeg = [VEToolLocator pathOfExecutable: @"ffmpeg"];
  if (ffmpeg == nil || ![[NSFileManager defaultManager] fileExistsAtPath: path])
    {
      if (error)
        *error = [NSError errorWithDomain: VEAudioSyncErrorDomain
                                     code: 1
                                 userInfo: @{ NSLocalizedDescriptionKey:
                   ffmpeg == nil
                     ? _(@"ffmpeg was not found. VideoEdit needs FFmpeg to read the sound of a clip.")
                     : _(@"The file could not be found.") }];
      return nil;
    }

  NSTask *task = [[NSTask new] autorelease];
  [task setLaunchPath: ffmpeg];
  [task setArguments: @[ @"-nostdin", @"-v", @"error",
                         @"-ss", [NSString stringWithFormat: @"%.3f", start],
                         @"-t", [NSString stringWithFormat: @"%.3f", duration],
                         @"-i", path, @"-vn", @"-ac", @"1",
                         @"-ar", [NSString stringWithFormat: @"%.0f", rate],
                         @"-f", @"f32le", @"-" ]];
  NSPipe *output = [NSPipe pipe];
  [task setStandardOutput: output];
  [task setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  [task launchRegistered];
  /* Read before waiting: the pipe would fill up and stop ffmpeg. */
  NSData *samples = [[output fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  if ([task terminationStatus] != 0 || [samples length] == 0)
    {
      if (error)
        *error = [NSError errorWithDomain: VEAudioSyncErrorDomain
                                     code: 2
                                 userInfo: @{ NSLocalizedDescriptionKey:
                   _(@"The audio could not be analyzed.") }];
      return nil;
    }
  return samples;
}

/* Cross-correlation through the Fourier transform: the lag at which the
 * two sounds line up best is the peak of their correlation. */
+ (BOOL)offsetOfSamples:(NSData *)probe
      relativeToSamples:(NSData *)reference
             sampleRate:(double)rate
                 offset:(double *)offset
             confidence:(double *)confidence
{
  NSUInteger countA = [reference length] / sizeof(float);
  NSUInteger countB = [probe length] / sizeof(float);
  if (countA == 0 || countB == 0)
    return NO;
  const float *a = [reference bytes];
  const float *b = [probe bytes];

  double energyA = 0.0, energyB = 0.0;
  for (NSUInteger i = 0; i < countA; i++)
    energyA += (double)a[i] * a[i];
  for (NSUInteger i = 0; i < countB; i++)
    energyB += (double)b[i] * b[i];
  if (energyA <= 0.0 || energyB <= 0.0)
    return NO;

  NSUInteger n = 1;
  while (n < countA + countB)
    n <<= 1;
  NSUInteger bins = n / 2 + 1;
  double *signal = fftw_malloc(sizeof(double) * n);
  fftw_complex *spectrumA = fftw_malloc(sizeof(fftw_complex) * bins);
  fftw_complex *spectrumB = fftw_malloc(sizeof(fftw_complex) * bins);
  fftw_plan forwardA = fftw_plan_dft_r2c_1d((int)n, signal, spectrumA,
                                            FFTW_ESTIMATE);
  fftw_plan forwardB = fftw_plan_dft_r2c_1d((int)n, signal, spectrumB,
                                            FFTW_ESTIMATE);
  fftw_plan backward = fftw_plan_dft_c2r_1d((int)n, spectrumA, signal,
                                            FFTW_ESTIMATE);

  memset(signal, 0, sizeof(double) * n);
  for (NSUInteger i = 0; i < countA; i++)
    signal[i] = a[i];
  fftw_execute(forwardA);
  memset(signal, 0, sizeof(double) * n);
  for (NSUInteger i = 0; i < countB; i++)
    signal[i] = b[i];
  fftw_execute(forwardB);

  /* conj(A) * B: element k of the inverse is the sum of a[i] b[i + k]. */
  for (NSUInteger k = 0; k < bins; k++)
    {
      double re = spectrumA[k][0] * spectrumB[k][0]
                  + spectrumA[k][1] * spectrumB[k][1];
      double im = spectrumA[k][0] * spectrumB[k][1]
                  - spectrumA[k][1] * spectrumB[k][0];
      spectrumA[k][0] = re;
      spectrumA[k][1] = im;
    }
  fftw_execute(backward);

  NSUInteger best = 0;
  for (NSUInteger k = 1; k < n; k++)
    if (signal[k] > signal[best])
      best = k;
  /* fftw leaves the inverse unscaled. */
  double peak = signal[best] / (double)n;
  long lag = best < n / 2 ? (long)best : (long)best - (long)n;

  fftw_destroy_plan(forwardA);
  fftw_destroy_plan(forwardB);
  fftw_destroy_plan(backward);
  fftw_free(signal);
  fftw_free(spectrumA);
  fftw_free(spectrumB);

  if (offset)
    *offset = lag / rate;
  if (confidence)
    *confidence = MAX(0.0, peak / sqrt(energyA * energyB));
  return YES;
}

@end
