/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESoundLevels.h"

#import "NSTask+VELaunch.h"
#import "VEBackgroundTask.h"
#import "VEProbeWorker.h"
#import "VEToolLocator.h"
#import "VETranscriptTexts.h"

#include <math.h>

static const int kPerSecond = 100;
static const int kSampleRate = 8000;
static const double kSilence = -100.0;

@implementation VESoundLevels

@synthesize data = _data;

- (instancetype)initWithData:(NSData *)data
{
  self = [super init];
  if (self != nil)
    _data = [data copy];
  return self;
}

- (void)dealloc
{
  [_data release];
  [super dealloc];
}

- (double)duration
{
  return (double)[_data length] / kPerSecond;
}

- (double)levelOfIndex:(NSInteger)index
{
  if (index < 0 || index >= (NSInteger)[_data length])
    return kSilence;
  return ((const unsigned char *)[_data bytes])[index] + kSilence;
}

- (double)levelAtTime:(double)time
{
  return [self levelOfIndex: (NSInteger)floor(time * kPerSecond + 1e-6)];
}

- (double)highestLevelFrom:(double)from to:(double)to
{
  double highest = kSilence;
  NSInteger last = (NSInteger)ceil(to * kPerSecond - 1e-6);
  for (NSInteger i = (NSInteger)floor(from * kPerSecond + 1e-6); i < last; i++)
    highest = MAX(highest, [self levelOfIndex: i]);
  return highest;
}

static unsigned char LevelOf(const int16_t *samples, NSUInteger count)
{
  double sum = 0.0;
  for (NSUInteger i = 0; i < count; i++)
    sum += (double)samples[i] * samples[i];
  double level = sum > 0.0
    ? 10.0 * log10(sum / count / (32768.0 * 32768.0)) : kSilence;
  return (unsigned char)lround(MAX(level, kSilence) - kSilence);
}

+ (NSError *)errorWithText:(NSString *)text
{
  return [NSError errorWithDomain: VEImportErrorDomain
                             code: VEImportErrorAnalysisFailed
                         userInfo: @{ NSLocalizedDescriptionKey: text }];
}

+ (instancetype)levelsOfFile:(NSString *)path task:(VEBackgroundTask *)task
                       error:(NSError **)error
{
  NSString *ffmpeg = [VEToolLocator pathOfExecutable: @"ffmpeg"];
  NSString *nice = [VEToolLocator pathOfExecutable: @"nice"];
  if (ffmpeg == nil || nice == nil)
    {
      if (error != NULL)
        *error = [self errorWithText:
          TL(@"ffmpeg was not found. VideoEdit needs FFmpeg to read the "
            @"sound of a clip.")];
      return nil;
    }
  NSTask *process = [[NSTask new] autorelease];
  [process setLaunchPath: nice];
  [process setArguments: @[ @"-n", @"19", ffmpeg, @"-nostdin", @"-v", @"quiet",
    @"-i", path, @"-map", @"0:a:0", @"-ac", @"1",
    @"-ar", [NSString stringWithFormat: @"%d", kSampleRate],
    @"-f", @"s16le", @"pipe:1" ]];
  NSPipe *pipe = [NSPipe pipe];
  [process setStandardOutput: pipe];
  [process setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  NSFileHandle *handle = [pipe fileHandleForReading];
  [process launchRegistered];

  static const NSUInteger kStep = kSampleRate / kPerSecond;
  NSMutableData *levels = [NSMutableData data];
  NSMutableData *rest = [NSMutableData data];
  while (![task isCancelled])
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      NSData *chunk = [handle readDataOfLength: 64 * 1024];
      NSUInteger length = [chunk length];
      [rest appendData: chunk];
      const int16_t *samples = [rest bytes];
      NSUInteger steps = [rest length] / sizeof(int16_t) / kStep;
      for (NSUInteger i = 0; i < steps; i++)
        {
          unsigned char level = LevelOf(samples + i * kStep, kStep);
          [levels appendBytes: &level length: 1];
        }
      [rest replaceBytesInRange:
        NSMakeRange(0, steps * kStep * sizeof(int16_t)) withBytes: NULL
                         length: 0];
      [pool release];
      if (length == 0)
        break;
    }
  /* Ends a program that is still writing. */
  [handle closeFile];
  [process waitUntilExit];
  if ([task isCancelled])
    return nil;
  if ([levels length] == 0)
    {
      if (error != NULL)
        *error = [self errorWithText: TL(@"The audio could not be analyzed.")];
      return nil;
    }
  return [[[self alloc] initWithData: levels] autorelease];
}

@end
