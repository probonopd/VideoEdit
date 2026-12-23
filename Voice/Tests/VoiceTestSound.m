/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VoiceTestSound.h"

#import <math.h>
#import <stdlib.h>

static NSString *theDirectory = nil;

@implementation VoiceTestSound
{
  NSData *_samples;
}

+ (NSString *)directory
{
  if (theDirectory == nil)
    {
      theDirectory = [[NSTemporaryDirectory() stringByAppendingPathComponent:
        [@"voice-test-" stringByAppendingString: [[NSUUID UUID] UUIDString]]]
          retain];
      [[NSFileManager defaultManager] createDirectoryAtPath: theDirectory
                                withIntermediateDirectories: YES
                                                 attributes: nil error: NULL];
    }
  return theDirectory;
}

+ (void)removeDirectory
{
  [[NSFileManager defaultManager] removeItemAtPath: theDirectory error: NULL];
}

+ (NSString *)ffmpeg
{
  for (NSString *directory in [@(getenv("PATH") ?: "/usr/bin")
         componentsSeparatedByString: @":"])
    {
      NSString *path = [directory stringByAppendingPathComponent: @"ffmpeg"];
      if ([[NSFileManager defaultManager] isExecutableFileAtPath: path])
        return path;
    }
  return nil;
}

+ (NSString *)runFFmpeg:(NSArray<NSString *> *)arguments
{
  NSTask *task = [[NSTask new] autorelease];
  NSPipe *pipe = [NSPipe pipe];
  [task setLaunchPath: [self ffmpeg]];
  [task setArguments: [@[ @"-nostdin", @"-hide_banner", @"-nostats", @"-y" ]
                        arrayByAddingObjectsFromArray: arguments]];
  [task setStandardError: pipe];
  [task launch];
  NSData *said = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  NSString *text = [[[NSString alloc] initWithData: said
    encoding: NSUTF8StringEncoding] autorelease];
  if ([task terminationStatus] != 0)
    [NSException raise: NSGenericException format: @"ffmpeg: %@", text];
  return text;
}

+ (instancetype)soundOfFile:(NSString *)path
{
  NSString *raw = [[self directory] stringByAppendingPathComponent: @"raw"];
  NSString *said = [self runFFmpeg: @[ @"-i", path, @"-map", @"0:a:0",
    @"-c:a", @"pcm_f32le", @"-f", @"f32le", raw ]];
  VoiceTestSound *sound = [[self new] autorelease];
  sound->_samples = [[NSData alloc] initWithContentsOfFile: raw];
  sound->_channels =
    [said rangeOfString: @"Hz, stereo"].location != NSNotFound ? 2 : 1;
  NSRange hertz = [said rangeOfString: @" Hz, "];
  NSRange before = [said rangeOfString: @", " options: NSBackwardsSearch
                                 range: NSMakeRange(0, hertz.location)];
  sound->_rate = [[said substringFromIndex: NSMaxRange(before)] doubleValue];
  sound->_count =
    [sound->_samples length] / sizeof(float) / sound->_channels;
  return sound;
}

- (void)dealloc
{
  [_samples release];
  [super dealloc];
}

- (double)sampleAt:(long long)index
{
  if (index < 0 || index >= _count)
    return 0.0;
  return ((const float *)[_samples bytes])[index * _channels];
}

- (double)levelFrom:(double)start to:(double)end
{
  double sum = 0.0;
  long long first = llround(start * _rate), last = llround(end * _rate);
  for (long long i = first; i < last; i++)
    sum += [self sampleAt: i] * [self sampleAt: i];
  double level = 10.0 * log10(sum / MAX(1, last - first) + 1e-30);
  return MAX(-120.0, level);
}

- (double)peak
{
  double peak = 0.0;
  const float *samples = [_samples bytes];
  for (NSUInteger i = 0; i < [_samples length] / sizeof(float); i++)
    peak = MAX(peak, fabs(samples[i]));
  return MAX(-120.0, 20.0 * log10(peak + 1e-30));
}

+ (double)loudnessOfFile:(NSString *)path
{
  NSString *said = [self runFFmpeg: @[ @"-i", path, @"-af", @"ebur128=dualmono=true",
                                       @"-f", @"null", @"-" ]];
  NSRange found = [said rangeOfString: @"    I:" options: NSBackwardsSearch];
  return [[said substringFromIndex: NSMaxRange(found)] doubleValue];
}

- (double)delayBehind:(VoiceTestSound *)other
{
  int range = (int)(0.05 * _rate);
  double best = -INFINITY;
  int delay = 0;
  long long length = MIN(_count, (long long)(8.0 * _rate));
  for (int lag = -range; lag <= range; lag++)
    {
      const float *a = [_samples bytes], *b = [other->_samples bytes];
      double sum = 0.0;
      for (long long i = MAX(0, lag);
           i < length && i - lag < other->_count; i++)
        sum += a[i * _channels] * b[(i - lag) * other->_channels];
      if (sum > best)
        {
          best = sum;
          delay = lag;
        }
    }
  return delay * 1000.0 / _rate;
}

+ (NSString *)writeSentencesNamed:(NSString *)name
                           levels:(const double[3])levels
                            times:(double[3][2])times
{
  NSArray *sentences = @[
    @"Open the file menu and choose export. Here you can pick the size of the film.",
    @"Now I am further away from the microphone, so this is much quieter.",
    @"She says this is a six second session. Click the big button and wait." ];
  NSMutableArray *arguments = [NSMutableArray array];
  NSMutableString *graph = [NSMutableString string];
  double position = 1.5;
  for (int i = 0; i < 3; i++)
    {
      NSString *path = [[self directory] stringByAppendingPathComponent:
        [NSString stringWithFormat: @"sentence%d.wav", i]];
      [self runFFmpeg: @[ @"-f", @"lavfi", @"-i",
        [NSString stringWithFormat: @"flite=voice=%@:text='%@'",
                  i == 1 ? @"rms" : @"slt", sentences[i]],
        @"-ar", @"48000", @"-ac", @"1", path ]];
      VoiceTestSound *sentence = [self soundOfFile: path];
      double length = sentence.count / 48000.0;
      double level = [sentence levelFrom: 0.0 to: length];
      [arguments addObjectsFromArray: @[ @"-i", path ]];
      [graph appendFormat: @"[%d]volume=%.2fdB,adelay=%d,apad=pad_len=%d[s%d];",
             i, levels[i] - level, i == 0 ? 1500 : 0, 96000, i];
      times[i][0] = position;
      times[i][1] = position + length;
      position += length + 2.0;
    }
  [graph appendString: @"[s0][s1][s2]concat=n=3:v=0:a=1"];
  NSString *result = [[self directory] stringByAppendingPathComponent: name];
  [arguments addObjectsFromArray: @[ @"-filter_complex", graph, result ]];
  [self runFFmpeg: arguments];
  return result;
}

+ (NSString *)addNoiseTo:(NSString *)path
{
  NSString *result = [[path stringByDeletingPathExtension]
    stringByAppendingString: @"-noisy.wav"];
  NSString *graph =
    @"anoisesrc=color=pink:r=48000:a=0.012:seed=3[hiss];"
    @"sine=f=50:r=48000,volume=-24dB[low];sine=f=150:r=48000,volume=-30dB[high];"
    @"[0:a][hiss][low][high]amix=inputs=4:normalize=0:duration=first";
  [self runFFmpeg: @[ @"-i", path, @"-filter_complex", graph,
                      @"-ac", @"1", result ]];
  return result;
}

@end
