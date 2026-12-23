/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VoiceEnhancer.h"

#import <stdio.h>
#import <string.h>

/* voice-enhance ffmpeg model input output [light|medium|strong] [stage off ...]
 * processes one file, to listen to it and to measure it. */
int main(int argc, char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  if (argc < 5)
    {
      fprintf(stderr, "usage: %s ffmpeg model input output "
              "[light|medium|strong] [stages to leave out]\n", argv[0]);
      return 2;
    }
  NSMutableArray *off = [NSMutableArray array];
  for (int i = 6; i < argc; i++)
    [off addObject: @(argv[i])];
  VoiceEnhanceSettings *settings = [VoiceEnhanceSettings
    settingsWithDictionary: @{ @"preset": argc > 5 ? @(argv[5]) : @"medium",
                               @"off": off }];
  VoiceEnhancer *enhancer = [[[VoiceEnhancer alloc]
    initWithFFmpegPath: @(argv[1]) modelPath: @(argv[2])
             inputPath: @(argv[3]) outputPath: @(argv[4])
              settings: settings] autorelease];
  NSError *error = nil;
  BOOL done = settings != nil && [enhancer run: &error];
  if (done)
    printf("%s: %.1f LUFS before the gain of %.1f dB\n",
           [[settings identifier] UTF8String], enhancer.measurement.loudness,
           [VoiceEnhanceChain gainForMeasurement: enhancer.measurement
                                        settings: settings]);
  else
    fprintf(stderr, "%s\n%s\n",
            [[error localizedDescription] ?: @"no such preset" UTF8String],
            [[error userInfo][VoiceEnhancerDetailKey] UTF8String] ?: "");
  [pool release];
  return done ? 0 : 1;
}
