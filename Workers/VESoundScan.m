/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESoundScan.h"
#import "VEBackgroundTask.h"
#import "VEPictureScanReader.h"
#import "VEPictureScanStore.h"

#include <complex.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

/* Ideas from: E. Scheirer and M. Slaney, "Construction and evaluation of a
 * robust multifeature speech/music discriminator", 1997 (pauses within
 * speech, tones that stay in music); EBU R 128 for the loudness, which FFmpeg
 * measures. */

/* Raise it when the answers change. */
static const int kVersion = 1;

static const int kRate = 48000;
/* A block of the level: a hundredth of a second. */
static const int kBlock = 480;
static const double kBlockSeconds = 0.01;
/* The spectrum is made at a third of the rate, of 64 ms every 32 ms. */
static const int kThird = 3;
#define SPECTRUM 1024
#define BINS 256
static const double kSpectrumSeconds = 0.032;

static const double kShortestSilence = 0.5;
static const double kShortestBreak = 0.3;
static const double kNothing = -120.0;
/* So much does the evenness of the spectrum of a voice change at least. */
static const double kVoice = 1.28;
/* And that of music at most; in between the neighbours decide. */
static const double kMusic = 1.1;

/* What one spectrum says. */
typedef struct
{
  /* Tones, and those of them that sounded a sixth of a second ago too. */
  float tones, staying;
  /* 0 a tone, 1 even noise. */
  float flat;
  /* How many tones there are. */
  int count;
  BOOL clipped;
} VESoundTones;

typedef struct
{
  double from, to;
} VESoundRange;

@interface VESoundScan ()
{
  double _from, _to;
  VEBackgroundTask *_task;

  float *_levels;
  size_t _levelCount;
  VESoundTones *_tones;
  size_t _toneCount;
  VESoundRange *_clips;
  int *_clipPlaces;
  size_t _clipCount;

  /* The rest of the last bytes, and the block that is being filled. */
  int _channels;
  char _rest[4];
  size_t _restLength;
  size_t _samples;
  double _energy;
  int _run[2];
  BOOL _clipped;

  float _window[SPECTRUM], _wave[SPECTRUM];
  int _waveCount, _thirds;
  float _sum;
  float complex _turns[SPECTRUM / 2];
  /* The tones of the last spectra, in turn. */
  unsigned char _peaks[8][BINS];
}
@end

#define VESoundAppend(list, count, item) \
  do { \
    if ((count) == 0 || ((count) >= 256 && ((count) & ((count) - 1)) == 0)) \
      (list) = realloc((list), MAX(256, (count) * 2) * sizeof *(list)); \
    (list)[(count)++] = (item); \
  } while (0)

static NSNumber *Rounded(double value)
{
  return @(round(value * 1000.0) / 1000.0);
}

static int CompareFloats(const void *a, const void *b)
{
  float x = *(const float *)a, y = *(const float *)b;
  return x < y ? -1 : x > y;
}

@implementation VESoundScan

- (instancetype)initFrom:(double)from to:(double)to
                    task:(VEBackgroundTask *)task
{
  self = [super init];
  if (self != nil)
    {
      _from = MAX(0.0, from);
      _to = to;
      _task = [task retain];
      for (int i = 0; i < SPECTRUM; i++)
        _window[i] = 0.5 - 0.5 * cos(2.0 * M_PI * i / SPECTRUM);
      for (int i = 0; i < SPECTRUM / 2; i++)
        _turns[i] = cexp(-2.0 * M_PI * I * i / SPECTRUM);
    }
  return self;
}

- (void)dealloc
{
  [_task release];
  free(_levels);
  free(_tones);
  free(_clips);
  free(_clipPlaces);
  [super dealloc];
}

#pragma mark - Measuring

- (void)transform:(float complex *)x
{
  for (int i = 1, j = 0; i < SPECTRUM; i++)
    {
      int bit = SPECTRUM >> 1;
      for (; j & bit; bit >>= 1)
        j ^= bit;
      j ^= bit;
      if (i < j)
        {
          float complex other = x[i];
          x[i] = x[j];
          x[j] = other;
        }
    }
  for (int length = 2; length <= SPECTRUM; length *= 2)
    for (int i = 0; i < SPECTRUM; i += length)
      for (int j = 0; j < length / 2; j++)
        {
          float complex turned = x[i + j + length / 2]
            * _turns[j * (SPECTRUM / length)];
          x[i + j + length / 2] = x[i + j] - turned;
          x[i + j] += turned;
        }
}

/* Up to 4 kHz: tones are bins that stand out of their surroundings. */
- (void)measureTones
{
  float complex x[SPECTRUM];
  for (int i = 0; i < SPECTRUM; i++)
    x[i] = _wave[i] * _window[i];
  [self transform: x];
  float power[BINS + 8];
  double sum = 0.0, logs = 0.0;
  for (int i = 0; i < BINS + 8; i++)
    {
      power[i] = crealf(x[i]) * crealf(x[i]) + cimagf(x[i]) * cimagf(x[i])
        + 1e-3;
      if (i >= 5 && i < BINS)
        {
          sum += power[i];
        }
    }
  double mean = sum / (BINS - 5);
  /* What is 40 dB below the rest does not count, it may be missing. */
  for (int i = 5; i < BINS; i++)
    logs += log(power[i] + mean * 1e-4);
  VESoundTones tones = { 0.0, 0.0, exp(logs / (BINS - 5)) / mean, 0,
    _clipped };
  _clipped = NO;
  unsigned char *peaks = _peaks[_toneCount % 8];
  const unsigned char *before = _peaks[(_toneCount + 3) % 8];
  memset(peaks, 0, BINS);
  for (int i = 6; i < BINS; i++)
    {
      if (power[i] < power[i - 1] || power[i] < power[i + 1]
          || power[i] < mean * 0.5)
        continue;
      /* On one side at least; on the other may be the next tone. */
      float around = MIN(power[i - 5] + power[i - 4],
                         power[i + 4] + power[i + 5]) / 2.0;
      if (power[i] < around * 20.0)
        continue;
      peaks[i] = 1;
      double part = sqrt(power[i]);
      tones.tones += part;
      tones.count++;
      if (_toneCount >= 5 && (before[i - 1] | before[i] | before[i + 1]))
        tones.staying += part;
    }
  VESoundAppend(_tones, _toneCount, tones);
}

- (void)addBytes:(const char *)bytes length:(size_t)length
{
  size_t frame = _channels * sizeof(int16_t);
  while (length > 0)
    {
      int16_t samples[2048];
      if (_restLength > 0 || length < frame)
        {
          _rest[_restLength++] = *bytes++;
          length--;
          if (_restLength < frame)
            continue;
          _restLength = 0;
          memcpy(samples, _rest, frame);
          [self addSamples: samples count: 1];
          continue;
        }
      size_t count = MIN(length, sizeof samples) / frame;
      memcpy(samples, bytes, count * frame);
      [self addSamples: samples count: count];
      bytes += count * frame;
      length -= count * frame;
    }
}

- (void)addSamples:(const int16_t *)samples count:(size_t)count
{
  for (size_t i = 0; i < count; i++, samples += _channels)
    {
      for (int c = 0; c < _channels; c++)
        {
          int size = abs(samples[c]);
          if (size >= 32766)
            {
              if (++_run[c] == 4)
                {
                  [self addClipAt: _from + _samples / (double)kRate];
                  _clipped = YES;
                }
            }
          else
            _run[c] = 0;
        }
      float left = samples[0] / 32768.0f;
      float right = samples[_channels - 1] / 32768.0f;
      _energy += (left * left + right * right) * 0.5f;
      _sum += left + right;
      if (++_samples % kBlock == 0)
        {
          float level = MAX(kNothing, 10.0 * log10(_energy / kBlock + 1e-12));
          VESoundAppend(_levels, _levelCount, level);
          _energy = 0.0;
        }
      if (++_thirds < kThird)
        continue;
      _thirds = 0;
      _wave[_waveCount++] = _sum;
      _sum = 0.0;
      if (_waveCount < SPECTRUM)
        continue;
      [self measureTones];
      memmove(_wave, _wave + SPECTRUM / 2, sizeof(float) * SPECTRUM / 2);
      _waveCount = SPECTRUM / 2;
    }
}

- (void)addClipAt:(double)time
{
  if (_clipCount > 0 && time - _clips[_clipCount - 1].to < 0.5)
    {
      _clips[_clipCount - 1].to = time;
      _clipPlaces[_clipCount - 1]++;
      return;
    }
  size_t places = _clipCount;
  VESoundRange clip = { time, time };
  VESoundAppend(_clips, _clipCount, clip);
  VESoundAppend(_clipPlaces, places, 1);
}

/* The level below which a share of the blocks of a stretch lie. */
- (double)levelOf:(double)share from:(size_t)from to:(size_t)to
{
  to = MIN(to, _levelCount);
  if (from >= to)
    return kNothing;
  float *sorted = malloc((to - from) * sizeof(float));
  memcpy(sorted, _levels + from, (to - from) * sizeof(float));
  qsort(sorted, to - from, sizeof(float), CompareFloats);
  double level = sorted[(size_t)((to - from - 1) * share)];
  free(sorted);
  return level;
}

- (double)timeOfBlock:(size_t)block
{
  return _from + block * kBlockSeconds;
}

/* Reads the file once. FFmpeg fills holes in the sound, so that the time is
 * that of the picture. */
- (BOOL)readFile:(NSString *)path answer:(NSMutableDictionary *)answer
           error:(NSError **)error
{
  __block int channels = 0;
  BOOL good = VEScanRun(@[ @"ffprobe", @"-v", @"error", @"-select_streams",
    @"a:0", @"-show_entries", @"stream=channels", @"-of",
    @"default=nk=1:nw=1", path ], nil, _task,
    ^(const char *bytes, size_t length) {
      for (size_t i = 0; i < length && bytes[i] != '\n'; i++)
        if (bytes[i] >= '0' && bytes[i] <= '9')
          channels = channels * 10 + bytes[i] - '0';
    }, nil);
  if ([_task isCancelled])
    return NO;
  if (!good || channels == 0)
    {
      if (error != NULL)
        *error = VEScanError(path, good ? _(@"%@ has no sound.")
                                        : _(@"%@ cannot be read."));
      return NO;
    }
  _channels = MIN(channels, 2);
  NSMutableArray *command = [NSMutableArray arrayWithObjects: @"ffmpeg",
    @"-hide_banner", @"-nostats", @"-nostdin", @"-threads", @"1", nil];
  if (_from > 0.0)
    [command addObjectsFromArray: @[ @"-ss",
      [NSString stringWithFormat: @"%.6f", _from] ]];
  if (_to > _from)
    [command addObjectsFromArray: @[ @"-t",
      [NSString stringWithFormat: @"%.6f", _to - _from] ]];
  [command addObjectsFromArray: @[ @"-i", path, @"-map", @"0:a:0", @"-af",
    [NSString stringWithFormat: @"aresample=%d:async=1:first_pts=0,"
      @"ebur128=peak=true:framelog=quiet", kRate],
    @"-ac", [NSString stringWithFormat: @"%d", _channels],
    @"-f", @"s16le", @"-" ]];
  /* The measured loudness comes last, after "Summary:". */
  __block BOOL summary = NO;
  good = VEScanRun(command, nil, _task,
    ^(const char *bytes, size_t length) {
      [self addBytes: bytes length: length];
    }, ^(const char *line) {
      double value = 0.0;
      summary = summary || strstr(line, "Summary:") != NULL;
      if (!summary)
        return;
      if (sscanf(line, " I: %lf LUFS", &value) == 1 && value > -69.9)
        answer[@"loudness"] = Rounded(value);
      else if (sscanf(line, " Peak: %lf dBFS", &value) == 1
               && isfinite(value))
        answer[@"truePeak"] = Rounded(value);
    });
  if (good && _levelCount > 0)
    return YES;
  if (![_task isCancelled] && error != NULL)
    *error = VEScanError(path, _(@"%@ cannot be read."));
  return NO;
}

#pragma mark - What was found

/* Stretches of blocks under a level. A crack of a few hundredths does not
 * end one. */
- (VESoundRange *)quietUnder:(double (^)(size_t block))limit
                    shortest:(double)shortest count:(size_t *)count
{
  VESoundRange *found = NULL;
  *count = 0;
  size_t begin = 0, end = 0;
  BOOL quiet = NO;
  for (size_t i = 0; i <= _levelCount; i++)
    {
      BOOL now = i < _levelCount && _levels[i] < limit(i);
      if (now)
        {
          if (!quiet)
            begin = i;
          quiet = YES;
          end = i + 1;
        }
      else if (quiet && (i == _levelCount || i - end >= 5))
        {
          quiet = NO;
          if ((end - begin) * kBlockSeconds >= shortest - 0.001)
            {
              VESoundRange range = { begin, end };
              VESoundAppend(found, *count, range);
            }
        }
    }
  return found;
}

/* How much the evenness of the spectrum changes around a second: voices go
 * from vowels to hisses all the time, music and noise do not. Only what
 * sounds counts. The letter is s, m, ? for one of both, or a space. */
- (char)kindAt:(double)time silence:(double)silence sure:(double *)sure
{
  size_t first = MAX(0.0, time - 2.0) / kSpectrumSeconds;
  size_t last = MIN((time + 3.0) / kSpectrumSeconds, _toneCount);
  double sum = 0.0, squares = 0.0, staying = 0.0, tones = 0.0;
  double loudness = 0.0, louder = 0.0;
  size_t count = 0, with = 0, chords = 0, clipped = 0;
  for (size_t i = first; i < last; i++)
    {
      size_t block = MIN((i + 1) * kSpectrumSeconds / kBlockSeconds,
                         _levelCount - 1);
      double level = _levels[block];
      if (level < silence)
        continue;
      double even = log(_tones[i].flat);
      sum += even;
      squares += even * even;
      loudness += level;
      louder += level * level;
      staying += _tones[i].staying;
      tones += _tones[i].tones;
      with += _tones[i].count > 0;
      chords += _tones[i].count > 1;
      clipped += _tones[i].clipped;
      count++;
    }
  /* Distorted sound hisses whatever it was. */
  if (count < 1.5 / kSpectrumSeconds || clipped * 10 > count)
    return ' ';
  double vary = sqrt(MAX(0.0, squares / count - sum / count * sum / count));
  double swell = sqrt(MAX(0.0, louder / count
                            - loudness / count * loudness / count));
  /* How often it goes from one to the other: at least once in a second,
   * where one sound only follows another it is once in all. */
  size_t turns = 0;
  int side = 0;
  for (size_t i = first; i < last; i++)
    {
      double off = log(_tones[i].flat) - sum / count;
      int now = off > 0.5 ? 1 : off < -0.5 ? -1 : side;
      turns += side != 0 && now != side;
      side = now;
    }
  if (vary > kVoice && with > count * 0.2
      && turns > (last - first) * kSpectrumSeconds)
    {
      *sure = MIN(0.95, 0.6 + (vary - kVoice));
      return 's';
    }
  if (vary > 0.25 && vary <= kVoice && with > count * 0.5
      && staying > tones * 0.03)
    {
      *sure = MIN(0.95, 0.6 + (kVoice - vary) * 0.7);
      return vary > kMusic ? '?' : 'm';
    }
  /* Several pure tones that swell; a hum or a test tone does not. */
  if (vary <= 0.25 && chords > count * 0.8 && staying > tones * 0.6
      && swell > 1.5)
    {
      *sure = 0.7;
      return 'm';
    }
  return ' ';
}

/* The stretches of one kind, from a letter for each second. */
- (NSArray *)rangesOf:(char)kind in:(const char *)kinds
                 sure:(const double *)sure count:(size_t)count
              silence:(const VESoundRange *)silence count:(size_t)silences
{
  NSMutableArray *found = [NSMutableArray array];
  void (^add)(double, double, double) = ^(double from, double to,
                                          double certain) {
    if (to - from >= 3.0)
      [found addObject: @{ @"from": Rounded(_from + from),
        @"to": Rounded(_from + to), @"sure": Rounded(certain) }];
  };
  for (size_t i = 0; i < count; i++)
    {
      if (kinds[i] != kind)
        continue;
      size_t end = i;
      double sum = 0.0;
      for (; end < count && kinds[end] == kind; end++)
        sum += sure[end];
      double certain = sum / (end - i);
      double from = i, to = MIN(end, _levelCount * kBlockSeconds);
      for (size_t j = 0; j < silences && from < to; j++)
        {
          double begin = silence[j].from * kBlockSeconds;
          double rest = silence[j].to * kBlockSeconds;
          if (rest <= from || begin >= to)
            continue;
          if (begin <= from)
            from = rest;
          else if (rest >= to)
            to = begin;
          else if (rest - begin >= 2.0)
            {
              add(from, begin, certain);
              from = rest;
            }
        }
      add(from, to, certain);
      i = end;
    }
  return found;
}

/* Rests of the voice, seen against how loud it is just there. */
- (NSArray *)breaksIn:(NSArray *)speech
{
  NSMutableArray *found = [NSMutableArray array];
  for (NSDictionary *range in speech)
    {
      size_t first = ([range[@"from"] doubleValue] - _from) / kBlockSeconds;
      size_t last = ([range[@"to"] doubleValue] - _from) / kBlockSeconds;
      size_t seconds = (last - first) / 100 + 1;
      double *limits = malloc(seconds * sizeof(double));
      for (size_t i = 0; i < seconds; i++)
        {
          size_t middle = first + i * 100 + 50;
          size_t from = middle > first + 500 ? middle - 500 : first;
          double voice = [self levelOf: 0.8 from: from to: middle + 500];
          double rest = [self levelOf: 0.05 from: from to: middle + 500];
          limits[i] = MIN(voice - 12.0, MAX(rest + 6.0, voice - 30.0));
        }
      size_t count = 0;
      VESoundRange *rests = [self quietUnder: ^double(size_t block) {
        return block < first || block >= last ? -HUGE_VAL
          : limits[(block - first) / 100];
      } shortest: kShortestBreak count: &count];
      for (size_t i = 0; i < count; i++)
        {
          size_t from = rests[i].from, to = rests[i].to;
          /* The quietest tenth of a second near the middle. */
          size_t best = (from + to) / 2;
          double least = HUGE_VAL;
          for (size_t j = from + 5; j + 5 <= to; j++)
            {
              double sum = 0.0;
              for (size_t k = j - 5; k < j + 5; k++)
                sum += _levels[k] / 10.0;
              sum += 6.0 * fabs(2.0 * j - from - to) / (to - from);
              if (sum < least)
                {
                  least = sum;
                  best = j;
                }
            }
          double length = (to - from) * kBlockSeconds;
          [found addObject: @{ @"time": Rounded([self timeOfBlock: best]),
            @"from": Rounded([self timeOfBlock: from]),
            @"to": Rounded([self timeOfBlock: to]),
            @"sure": Rounded(MIN(0.95, 0.4 + length * 0.6)) }];
        }
      free(rests);
      free(limits);
    }
  return found;
}

- (NSDictionary *)scanFile:(NSString *)path error:(NSError **)error
{
  NSMutableDictionary *answer = [NSMutableDictionary dictionary];
  if (![self readFile: path answer: answer error: error])
    return nil;
  answer[@"version"] = @(kVersion);
  answer[@"from"] = Rounded(_from);
  answer[@"to"] = Rounded([self timeOfBlock: _levelCount]);

  /* Silence is what is hardly louder than the quiet tenth of the film. */
  double rest = [self levelOf: 0.1 from: 0 to: _levelCount];
  double loud = [self levelOf: 0.95 from: 0 to: _levelCount];
  double limit = MAX(-50.0, MIN(-40.0, rest) + 10.0);
  if (loud > -35.0)
    limit = MIN(limit, loud - 12.0);
  if (rest < limit)
    answer[@"noiseFloor"] = Rounded(rest);
  size_t seconds = _levelCount / 100 + 1;
  char *kinds = malloc(seconds), *smooth = malloc(seconds);
  double *sure = calloc(seconds, sizeof(double));
  for (size_t i = 0; i < seconds; i++)
    kinds[i] = [self kindAt: i silence: limit sure: sure + i];
  for (size_t i = 1; i < seconds; i++)
    if (kinds[i] == '?' && kinds[i - 1] != ' ')
      kinds[i] = kinds[i - 1];
  for (size_t i = seconds - 1; i-- > 0; )
    if (kinds[i] == '?' && kinds[i + 1] != ' ')
      kinds[i] = kinds[i + 1];
  /* One second is what most around it are. */
  for (size_t i = 0; i < seconds; i++)
    {
      int voices = 0, tones = 0, all = 0;
      for (size_t j = i > 2 ? i - 2 : 0; j <= i + 2 && j < seconds; j++)
        {
          voices += kinds[j] == 's';
          tones += kinds[j] == 'm';
          all++;
        }
      smooth[i] = voices * 2 > all ? 's' : tones * 2 > all ? 'm' : ' ';
    }
  /* The quiet end of a tone is no silence, however loud the music is. */
  size_t silences = 0;
  VESoundRange *silence = [self quietUnder: ^double(size_t block) {
    return smooth[block / 100] == 'm' ? MIN(limit, -50.0) : limit;
  } shortest: kShortestSilence count: &silences];
  NSMutableArray *quiet = [NSMutableArray array];
  for (size_t i = 0; i < silences; i++)
    [quiet addObject: @{ @"from": Rounded([self timeOfBlock: silence[i].from]),
      @"to": Rounded([self timeOfBlock: silence[i].to]),
      @"level": Rounded([self levelOf: 0.5 from: silence[i].from
                                   to: silence[i].to]) }];
  answer[@"silence"] = quiet;

  NSArray *speech = [self rangesOf: 's' in: smooth sure: sure count: seconds
                           silence: silence count: silences];
  answer[@"speech"] = speech;
  answer[@"music"] = [self rangesOf: 'm' in: smooth sure: sure count: seconds
                            silence: silence count: silences];
  answer[@"breaks"] = [self breaksIn: speech];
  free(kinds);
  free(smooth);
  free(sure);
  free(silence);

  NSMutableArray *clipping = [NSMutableArray array];
  for (size_t i = 0; i < _clipCount; i++)
    [clipping addObject: @{ @"from": Rounded(_clips[i].from),
      @"to": Rounded(_clips[i].to), @"count": @(_clipPlaces[i]) }];
  answer[@"clipping"] = clipping;
  return answer;
}

+ (NSString *)nameForFile:(NSString *)path from:(double)from to:(double)to
{
  return [VEPictureScanStore nameForFile: path question:
    [NSString stringWithFormat: @"sound %d %.3f %.3f", kVersion,
              MAX(0.0, from), to > from ? to : 0.0]];
}

+ (NSDictionary *)keptScanOfFile:(NSString *)path
                            from:(double)from to:(double)to
{
  return [VEPictureScanStore answerNamed:
    [self nameForFile: path from: from to: to]];
}

+ (NSDictionary *)scanOfFile:(NSString *)path from:(double)from to:(double)to
                        task:(VEBackgroundTask *)task
                       error:(NSError **)error
{
  NSString *name = [self nameForFile: path from: from to: to];
  NSDictionary *answer = [VEPictureScanStore answerNamed: name];
  if (answer != nil)
    return answer;
  VESoundScan *scan = [[self alloc] initFrom: from to: to task: task];
  answer = [scan scanFile: path error: error];
  [scan release];
  if ([task isCancelled])
    return nil;
  if (answer != nil)
    [VEPictureScanStore keepAnswer: answer named: name];
  return answer;
}

#pragma mark - Picture and sound together

/* Where ranges of the first list are, and those of the second are or are
 * not. */
static NSArray *Common(NSArray *these, NSArray *those, BOOL inside,
                       double from, double to)
{
  NSMutableArray *found = [NSMutableArray array];
  void (^add)(double, double) = ^(double begin, double end) {
    if (end - begin >= 1.0)
      [found addObject: @{ @"from": Rounded(begin), @"to": Rounded(end) }];
  };
  for (NSDictionary *range in these)
    {
      double begin = MAX(from, [range[@"from"] doubleValue]);
      double end = MIN(to, [range[@"to"] doubleValue]);
      for (NSDictionary *other in those)
        {
          double first = [other[@"from"] doubleValue];
          double last = [other[@"to"] doubleValue];
          if (last <= begin || first >= end)
            continue;
          if (inside)
            add(MAX(begin, first), MIN(end, last));
          else
            {
              add(begin, first);
              begin = last;
            }
        }
      if (!inside)
        add(begin, end);
    }
  return found;
}

+ (NSDictionary *)comparePicture:(NSDictionary *)picture
                           sound:(NSDictionary *)sound
{
  double from = MAX([picture[@"from"] doubleValue],
                    [sound[@"from"] doubleValue]);
  double to = MIN([picture[@"to"] doubleValue], [sound[@"to"] doubleValue]);
  NSArray *stills = picture[@"stills"], *silence = sound[@"silence"];
  return @{
    @"soundOverStill": Common(stills, silence, NO, from, to),
    @"pictureInSilence": Common(silence, stills, NO, from, to),
    @"idle": Common(stills, silence, YES, from, to)
  };
}

@end
