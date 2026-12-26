/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "Testing.h"
#import "VoiceEnhancer.h"
#import "VoiceTestSound.h"

#import <math.h>

static NSString *theModel = nil;

static NSString *PathNamed(NSString *name)
{
  return [[VoiceTestSound directory] stringByAppendingPathComponent: name];
}

static VoiceEnhancer *Enhancer(NSString *input, NSString *name,
                               VoiceEnhanceSettings *settings)
{
  return [[[VoiceEnhancer alloc] initWithFFmpegPath: [VoiceTestSound ffmpeg]
    modelPath: theModel inputPath: input outputPath: PathNamed(name)
    settings: settings] autorelease];
}

/* The error code, 0 when it went well. */
static NSInteger CodeOfRun(VoiceEnhancer *enhancer)
{
  NSError *error = nil;
  if ([enhancer run: &error])
    return 0;
  if ([error code] == VoiceEnhancerErrorFailed)
    NSLog(@"%@ %@", error, [error userInfo][VoiceEnhancerDetailKey]);
  return [error code];
}

static VoiceTestSound *Enhanced(NSString *input, VoiceEnhanceSettings *settings)
{
  NSInteger code = CodeOfRun(Enhancer(input, @"out.wav", settings));
  if (code != 0)
    [NSException raise: NSGenericException format: @"error %ld", (long)code];
  return [VoiceTestSound soundOfFile: PathNamed(@"out.wav")];
}

static BOOL NothingUnfinished(void)
{
  for (NSString *name in [[NSFileManager defaultManager]
         contentsOfDirectoryAtPath: [VoiceTestSound directory] error: NULL])
    if ([name rangeOfString: [VoiceEnhancer unfinishedFileMark]].location
        != NSNotFound)
      return NO;
  return YES;
}

static void WaitUntil(BOOL (^done)(void))
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 60.0];
  while (!done() && [end timeIntervalSinceNow] > 0.0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
      beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

/* The difference between the loudest and the quietest sentence, and the
 * loudest pause before a sentence. */
static void Measure(VoiceTestSound *sound, double times[3][2],
                    double *spread, double *pause)
{
  double high = -INFINITY, low = INFINITY;
  *pause = -INFINITY;
  for (int i = 0; i < 3; i++)
    {
      double level = [sound levelFrom: times[i][0] to: times[i][1]];
      high = MAX(high, level);
      low = MIN(low, level);
      *pause = MAX(*pause, [sound levelFrom: times[i][0] - 0.7
                                         to: times[i][0] - 0.15]);
    }
  *spread = high - low;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  theModel = [[[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent: @"../VoiceModel/std.rnnn"] retain];
  VoiceEnhanceSettings *medium = [VoiceEnhanceSettings defaultSettings];

  double times[3][2];
  const double levels[3] = { -20.0, -33.0, -15.0 };
  NSString *clean = [VoiceTestSound writeSentencesNamed: @"voice.wav"
                                                 levels: levels times: times];
  NSString *noisy = [VoiceTestSound addNoiseTo: clean];
  VoiceTestSound *original = [VoiceTestSound soundOfFile: clean];
  VoiceTestSound *before = [VoiceTestSound soundOfFile: noisy];

  /* The neural network leaves much of a hiss under the voice. Above the
   * voice there is nothing else, so it shows there. */
  START_SET("hiss under the voice")
    NSString *mix = @"anoisesrc=r=48000:a=0.05:s=7[n];[0:a]aresample=48000[v];"
                    @"[v][n]amix=inputs=2:duration=first:normalize=0";
    [VoiceTestSound runFFmpeg: @[ @"-y", @"-i", clean, @"-filter_complex", mix,
      PathNamed(@"hissing.wav") ]];
    Enhanced(PathNamed(@"hissing.wav"), medium);
    [VoiceTestSound runFFmpeg: @[ @"-y", @"-i", PathNamed(@"out.wav"),
      @"-af", @"highpass=f=15000,highpass=f=15000", PathNamed(@"high.wav") ]];
    VoiceTestSound *high =
      [VoiceTestSound soundOfFile: PathNamed(@"high.wav")];
    double hiss = [high levelFrom: times[0][0] to: times[0][1]];
    PASS(hiss < -55.0, "it has %.1f dB", hiss);
  END_SET("hiss under the voice")

  START_SET("a noisy recording")
    double spreadBefore, pauseBefore;
    Measure(before, times, &spreadBefore, &pauseBefore);
    for (NSInteger preset = 0; preset < 3; preset++)
      {
        VoiceTestSound *after =
          Enhanced(noisy, [VoiceEnhanceSettings settingsWithPreset: preset]);
        double loudness =
          [VoiceTestSound loudnessOfFile: PathNamed(@"out.wav")];
        double spread, pause;
        Measure(after, times, &spread, &pause);
        double delay = [after delayBehind: original];
        const char *name =
          [[VoiceEnhanceSettings titleOfPreset: preset] UTF8String];
        const double widest[] = { 6.0, 4.0, 3.0 };
        const double loudest[] = { -50.0, -55.0, -58.0 };
        PASS(spread < widest[preset],
             "%s: sentences lie %.1f dB apart, before %.1f", name, spread,
             spreadBefore);
        PASS(pause < loudest[preset],
             "%s: the loudest pause has %.1f dB, before %.1f", name, pause,
             pauseBefore);
        PASS(fabs(loudness + 16.0) < 1.0, "%s: %.1f LUFS", name, loudness);
        PASS([after peak] < -1.4, "%s: the highest peak is %.2f dB", name,
             [after peak]);
        PASS(after.count == before.count, "%s: %lld samples, before %lld",
             name, after.count, before.count);
        PASS(fabs(delay) < 0.5, "%s: moved by %.2f ms", name, delay);
        /* The synthetic voice breathes a little before it speaks. */
        double said = times[0][0];
        double whole = [original levelFrom: said to: times[0][1]];
        while ([original levelFrom: said to: said + 0.01] < whole - 25.0)
          said += 0.01;
        double begin = [after levelFrom: said to: said + 0.08]
          - [after levelFrom: times[0][0] to: times[0][1]]
          - [original levelFrom: said to: said + 0.08] + whole;
        PASS(begin > -3.0, "%s: the first word begins %.1f dB off", name, begin);
        PASS(after.channels == 1, "%s: mono stays mono", name);
      }
    VoiceEnhancer *both = Enhancer(noisy, @"both.wav",
                                   [VoiceEnhanceSettings defaultSettings]);
    both.alwaysStereo = YES;
    NSInteger code = CodeOfRun(both);
    VoiceTestSound *stereo = [VoiceTestSound soundOfFile: PathNamed(@"both.wav")];
    PASS(code == 0 && stereo.channels == 2 && stereo.count == before.count,
         "or gets the same on both sides when that is asked for");
    double loud = [VoiceTestSound loudnessOfFile: PathNamed(@"both.wav")];
    PASS(fabs(loud + 16.0) < 1.0, "and is as loud: %.1f LUFS", loud);
    PASS(NothingUnfinished(), "no unfinished file is left");
  END_SET("a noisy recording")

  START_SET("a clean recording")
    const double even[3] = { -20.0, -20.0, -20.0 };
    double at[3][2];
    NSString *path = [VoiceTestSound writeSentencesNamed: @"even.wav"
                                                  levels: even times: at];
    VoiceTestSound *was = [VoiceTestSound soundOfFile: path];
    VoiceTestSound *after = Enhanced(path, medium);
    double change = 0.0;
    int count = 0;
    /* The same gain everywhere is no damage; what differs from it is. */
    double gain = [after levelFrom: at[0][0] to: at[2][1]]
      - [was levelFrom: at[0][0] to: at[2][1]];
    for (double t = at[0][0]; t < at[0][1]; t += 0.1)
      if ([was levelFrom: t to: t + 0.1] > -35.0)
        {
          change += fabs([after levelFrom: t to: t + 0.1]
                         - [was levelFrom: t to: t + 0.1] - gain);
          count++;
        }
    PASS(count > 20 && change / count < 3.0,
         "a tenth of a second changes by %.1f dB on average", change / count);
  END_SET("a clean recording")

  START_SET("kinds of files")
    NSString *stereo = PathNamed(@"a:b, 'c' [d].wav");
    [VoiceTestSound runFFmpeg: @[ @"-i", noisy, @"-af",
      @"pan=stereo|c0=c0|c1=0.5*c0", @"-ar", @"44100", stereo ]];
    VoiceTestSound *source = [VoiceTestSound soundOfFile: stereo];
    VoiceTestSound *after = Enhanced(stereo, medium);
    PASS(after.channels == 2 && after.rate == 48000.0,
         "stereo at 44100 Hz becomes stereo at 48000 Hz");
    PASS(llabs(after.count - source.count * 160 / 147) <= 1,
         "and is as long: %.5f and %.5f s", after.count / 48000.0,
         source.count / 44100.0);

    NSString *twice = PathNamed(@"twice.m4a");
    [VoiceTestSound runFFmpeg: @[ @"-i", noisy, @"-ac", @"2", @"-c:a", @"aac",
                                  twice ]];
    after = Enhanced(twice, medium);
    PASS(after.channels == 1, "the same sound on both sides becomes mono");
    PASS(fabs([after delayBehind: original]) < 0.5, "and is not moved");

    NSString *phone = PathNamed(@"phone.wav");
    [VoiceTestSound runFFmpeg: @[ @"-i", noisy, @"-ar", @"8000", phone ]];
    after = Enhanced(phone, medium);
    PASS(llabs(after.count - before.count) <= 6, "8000 Hz work as well");

    for (NSNumber *length in @[ @1, @100, @4800, @24000 ])
      {
        NSString *brief = PathNamed(@"brief.wav");
        [VoiceTestSound runFFmpeg: @[ @"-ss", @"2", @"-i", noisy, @"-af",
          [NSString stringWithFormat: @"atrim=end_sample=%@", length], brief ]];
        after = Enhanced(brief, medium);
        PASS(after.count == [length longLongValue],
             "%lld samples stay as many", [length longLongValue]);
      }

    NSString *silence = PathNamed(@"silence.wav");
    [VoiceTestSound runFFmpeg: @[ @"-f", @"lavfi", @"-i",
      @"anullsrc=r=48000:cl=mono", @"-t", @"5", silence ]];
    after = Enhanced(silence, medium);
    PASS([after peak] < -90.0 && after.count == 240000, "silence stays silent");

    NSString *hiss = PathNamed(@"hiss.wav");
    [VoiceTestSound runFFmpeg: @[ @"-f", @"lavfi", @"-i",
      @"anoisesrc=color=pink:r=48000:a=0.001:seed=4", @"-t", @"10", hiss ]];
    for (NSInteger preset = 0; preset < 3; preset++)
      {
        after = Enhanced(hiss,
                         [VoiceEnhanceSettings settingsWithPreset: preset]);
        double level = [after levelFrom: 1.0 to: 9.0];
        double was = [[VoiceTestSound soundOfFile: hiss] levelFrom: 1.0 to: 9.0];
        PASS(level < was + 1.0,
             "a recording of nothing does not get louder: %.1f, before %.1f",
             level, was);
      }

    /* Two sound streams beside a picture; the voice is the second, and
     * begins half a second later than the picture. */
    NSString *film = PathNamed(@"film.mkv");
    [VoiceTestSound runFFmpeg: @[ @"-f", @"lavfi", @"-i",
      @"color=size=64x64:rate=25:duration=10", @"-f", @"lavfi", @"-i",
      @"sine=f=440:r=48000:duration=10", @"-itsoffset", @"0.5", @"-i", clean,
      @"-map", @"0:v", @"-map", @"1:a", @"-map", @"2:a",
      @"-c:v", @"mpeg4", @"-c:a", @"pcm_s16le", film ]];
    VoiceEnhancer *second = Enhancer(film, @"second.wav", medium);
    second.streamIndex = 1;
    PASS(CodeOfRun(second) == 0, "the second sound stream is processed");
    after = [VoiceTestSound soundOfFile: PathNamed(@"second.wav")];
    PASS([after levelFrom: 0.0 to: 1.9] < -60.0
         && [after levelFrom: times[0][0] + 0.5 to: times[0][0] + 1.0] > -35.0,
         "and has silence for the time that it begins later");
    PASS(llabs(after.count - original.count - 24000) <= 48,
         "which is part of its length: %lld and %lld", after.count,
         original.count);
    second = Enhancer(film, @"third.wav", medium);
    second.streamIndex = 2;
    PASS(CodeOfRun(second) == VoiceEnhancerErrorNoSound,
         "a stream that is not there is an error");
  END_SET("kinds of files")

  START_SET("switches")
    VoiceEnhanceSettings *nothing = medium;
    for (NSInteger stage = 0; stage < VoiceEnhanceStageCount; stage++)
      nothing = [nothing settingsWithStage: stage on: NO];
    VoiceTestSound *after = Enhanced(noisy, nothing);
    PASS(fabs([after levelFrom: 0.0 to: 9.0] - [before levelFrom: 0.0 to: 9.0])
           < 0.1 && after.count == before.count,
         "with every stage off the sound is the original");
    for (NSInteger stage = 0; stage < VoiceEnhanceStageCount; stage++)
      {
        after = Enhanced(noisy, [medium settingsWithStage: stage on: NO]);
        PASS(after.count == before.count
             && fabs([after delayBehind: original]) < 0.5,
             "without %s nothing is moved",
             [[VoiceEnhanceSettings titleOfStage: stage] UTF8String]);
      }
    NSString *live = PathNamed(@"live.wav");
    [VoiceTestSound runFFmpeg: @[ @"-i", noisy, @"-af",
      [VoiceEnhanceChain liveFilterForSettings: medium modelPath: theModel],
      live ]];
    after = [VoiceTestSound soundOfFile: live];
    double spread, pause;
    Measure(after, times, &spread, &pause);
    PASS(spread < 4.0 && pause < -50.0,
         "live: %.1f dB between sentences, pauses at %.1f dB", spread, pause);
    PASS(fabs([after delayBehind: original]) < 0.5, "live: nothing is moved");
    PASS(fabs([VoiceTestSound loudnessOfFile: live] + 16.0) < 5.0,
         "live: %.1f LUFS", [VoiceTestSound loudnessOfFile: live]);
  END_SET("switches")

  START_SET("what goes wrong")
    NSString *text = PathNamed(@"text.wav");
    [@"no sound" writeToFile: text atomically: NO
                    encoding: NSUTF8StringEncoding error: NULL];
    PASS(CodeOfRun(Enhancer(text, @"x.wav", medium))
           == VoiceEnhancerErrorUnreadableInput, "a file of another kind");
    PASS(CodeOfRun(Enhancer(PathNamed(@"none"), @"x.wav", medium))
           == VoiceEnhancerErrorUnreadableInput, "a file that is gone");
    PASS(CodeOfRun(Enhancer(clean, @"none/x.wav", medium))
           == VoiceEnhancerErrorCannotWrite, "a directory that is gone");
    NSString *right = theModel;
    theModel = text;
    PASS(CodeOfRun(Enhancer(clean, @"x.wav", medium))
           == VoiceEnhancerErrorNoModel, "a file that is no model");
    theModel = PathNamed(@"none");
    PASS(CodeOfRun(Enhancer(clean, @"x.wav", medium))
           == VoiceEnhancerErrorNoModel, "a model that is gone");
    PASS(CodeOfRun(Enhancer(clean, @"y.wav",
           [medium settingsWithStage: VoiceEnhanceStageNoiseReduction on: NO]))
           == 0, "which only the noise reduction needs");
    theModel = right;

    /* An ffmpeg that knows no such filter. */
    NSString *poor = PathNamed(@"poor-ffmpeg");
    [@"#!/bin/sh\necho \"[AVFilterGraph] No such filter: 'arnndn'\" >&2\nexit 8\n"
      writeToFile: poor atomically: NO encoding: NSUTF8StringEncoding
            error: NULL];
    [[NSFileManager defaultManager]
      setAttributes: @{ NSFilePosixPermissions: @0755 }
       ofItemAtPath: poor error: NULL];
    VoiceEnhancer *enhancer = [[[VoiceEnhancer alloc]
      initWithFFmpegPath: poor modelPath: theModel inputPath: clean
              outputPath: PathNamed(@"x.wav") settings: medium] autorelease];
    PASS(CodeOfRun(enhancer) == VoiceEnhancerErrorMissingFilter,
         "an ffmpeg without the filter");
    enhancer = [[[VoiceEnhancer alloc]
      initWithFFmpegPath: PathNamed(@"none") modelPath: theModel
               inputPath: clean outputPath: PathNamed(@"x.wav")
                settings: medium] autorelease];
    PASS(CodeOfRun(enhancer) == VoiceEnhancerErrorNoFFmpeg, "no ffmpeg");
    PASS(![[NSFileManager defaultManager] fileExistsAtPath: PathNamed(@"x.wav")]
         && NothingUnfinished(), "a failure leaves no file");
  END_SET("what goes wrong")

  START_SET("in the background")
    NSString *longer = PathNamed(@"longer.wav");
    [VoiceTestSound runFFmpeg: @[ @"-stream_loop", @"20", @"-i", noisy,
                                  @"-t", @"300", longer ]];
    __block int ends = 0;
    __block double last = 0.0;
    __block BOOL rising = YES;
    __block NSInteger steps = 0;
    __block NSError *problem = nil;
    VoiceEnhancer *enhancer = Enhancer(longer, @"long-out.wav", medium);
    enhancer.progressHandler = ^(double progress) {
      rising = rising && progress >= last && progress <= 1.0;
      last = progress;
      steps++;
    };
    enhancer.completionHandler = ^(NSError *error) {
      ends++;
      problem = [error retain];
    };
    NSDate *start = [NSDate date];
    [enhancer start];
    WaitUntil(^{ return (BOOL)(ends > 0); });
    double seconds = -[start timeIntervalSinceNow];
    PASS(ends == 1 && problem == nil, "it ends once, well");
    PASS(rising && last == 1.0 && steps > 3, "progress rises to the end");
    PASS(seconds < 60.0, "5 minutes of sound take %.1f s", seconds);

    ends = 0;
    enhancer = Enhancer(longer, @"cancelled.wav", medium);
    enhancer.progressHandler = ^(double progress) { last = -progress; };
    enhancer.completionHandler = ^(NSError *error) {
      ends++;
      problem = [error retain];
    };
    [enhancer start];
    WaitUntil(^{ return (BOOL)(last < 0.0); });
    [enhancer cancel];
    WaitUntil(^{ return (BOOL)(ends > 0); });
    PASS(ends == 1 && [problem code] == VoiceEnhancerErrorCancelled,
         "it can be cancelled");
    PASS(![[NSFileManager defaultManager]
             fileExistsAtPath: PathNamed(@"cancelled.wav")]
         && NothingUnfinished(), "which leaves no file");
  END_SET("in the background")

  [VoiceTestSound removeDirectory];
  [pool release];
  return 0;
}
