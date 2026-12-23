/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEWaitingFinder.h"
#import "VEBackgroundTask.h"
#import "VEInputEvents.h"
#import "VEToolLocator.h"
#import "NSTask+VELaunch.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

static const int kFramesPerSecond = 5;
static const int kSoundRate = 8000;
static const double kSoundStep = 0.1;
/* What remains of the waiting on both sides, so that a cut can breathe and
 * a zoom has time to get to the next click, and how much there has to be to
 * cut. */
static const double kAfter = 0.5;
static const double kBefore = 1.0;
static const double kShortest = 1.5;
/* A text cursor is no wider and no higher than this. */
static const int kCursorWidth = 5;
static const int kCursorHeight = 64;
static const int kNoticeable = 24;

@implementation VEStillness
{
  int _width;
  int _height;
  unsigned char *_reference;
  double _start;
  double _last;
  BOOL _begun;
  NSMutableArray<NSArray<NSNumber *> *> *_ranges;
}

- (instancetype)initWithWidth:(int)width height:(int)height
{
  self = [super init];
  if (self != nil)
    {
      _width = width;
      _height = height;
      _reference = malloc((size_t)width * height);
      _ranges = [NSMutableArray new];
    }
  return self;
}

- (void)dealloc
{
  free(_reference);
  [_ranges release];
  [super dealloc];
}

- (BOOL)looksLike:(const unsigned char *)pixels
{
  int left = _width, right = -1, top = -1, bottom = -1;
  for (int y = 0; y < _height; y++)
    {
      const unsigned char *a = _reference + (size_t)y * _width;
      const unsigned char *b = pixels + (size_t)y * _width;
      if (memcmp(a, b, _width) == 0)
        continue;
      for (int x = 0; x < _width; x++)
        if (abs(a[x] - b[x]) > kNoticeable)
          {
            left = MIN(left, x);
            right = MAX(right, x);
            if (top < 0)
              top = y;
            bottom = y;
          }
      if (right - left >= kCursorWidth
          || (top >= 0 && bottom - top >= kCursorHeight))
        return NO;
    }
  return YES;
}

- (void)endRange
{
  if (_begun && _last > _start)
    [_ranges addObject: @[ @(_start), @(_last) ]];
}

- (void)addFrame:(const unsigned char *)pixels atTime:(double)time
{
  if (!_begun || ![self looksLike: pixels])
    {
      [self endRange];
      memcpy(_reference, pixels, (size_t)_width * _height);
      _start = time;
      _begun = YES;
    }
  _last = time;
}

- (NSArray<NSArray<NSNumber *> *> *)ranges
{
  [self endRange];
  _begun = NO;
  return _ranges;
}

@end

@implementation VEWaitingFinder

/* What FFmpeg makes of a file, in pieces of one size. */
+ (BOOL)readFile:(NSString *)path from:(double)from to:(double)to
       arguments:(NSArray<NSString *> *)output size:(NSUInteger)size
            task:(VEBackgroundTask *)task error:(NSError **)error
           piece:(void (^)(const unsigned char *bytes))piece
{
  NSString *ffmpeg = [VEToolLocator pathOfExecutable: @"ffmpeg"];
  NSMutableArray *arguments = [NSMutableArray arrayWithArray:
    @[ @"-v", @"error", @"-nostdin",
       @"-ss", [NSString stringWithFormat: @"%.3f", from],
       @"-t", [NSString stringWithFormat: @"%.3f", to - from],
       @"-i", path ]];
  [arguments addObjectsFromArray: output];
  [arguments addObject: @"-"];
  NSUInteger pieces = 0;
  if (ffmpeg != nil)
    {
      NSTask *process = [[NSTask new] autorelease];
      NSPipe *pipe = [NSPipe pipe];
      [process setLaunchPath: ffmpeg];
      [process setArguments: arguments];
      [process setStandardInput: [NSFileHandle fileHandleWithNullDevice]];
      [process setStandardOutput: pipe];
      [process setStandardError: [NSFileHandle fileHandleWithNullDevice]];
      [process launchRegistered];
      while (![task isCancelled])
        {
          NSAutoreleasePool *pool = [NSAutoreleasePool new];
          NSData *data = [[pipe fileHandleForReading]
                           readDataOfLength: size];
          BOOL whole = [data length] == size;
          if (whole)
            {
              piece([data bytes]);
              pieces++;
            }
          [pool drain];
          if (!whole)
            break;
        }
      if ([task isCancelled])
        [process terminate];
      [[pipe fileHandleForReading] closeFile];
      [process waitUntilExit];
    }
  if (pieces > 0 || [task isCancelled])
    return YES;
  if (error != NULL)
    *error = [NSError errorWithDomain: NSCocoaErrorDomain
                                 code: NSFileReadUnknownError
                             userInfo: @{ NSLocalizedDescriptionKey:
      [NSString stringWithFormat: _(@"%@ cannot be read."),
                [path lastPathComponent]] }];
  return NO;
}

static int CompareNumbers(const void *a, const void *b)
{
  double x = *(const double *)a, y = *(const double *)b;
  return x < y ? -1 : x > y;
}

/* The steps of a sound in which somebody speaks or something plays: louder
 * than the room, which is what the quiet tenth of it sounds like. */
+ (NSIndexSet *)loudStepsOfLevels:(NSArray<NSNumber *> *)levels
{
  NSMutableIndexSet *loud = [NSMutableIndexSet indexSet];
  NSUInteger count = [levels count];
  if (count == 0)
    return loud;
  double *sorted = malloc(count * sizeof(double));
  for (NSUInteger i = 0; i < count; i++)
    sorted[i] = [levels[i] doubleValue];
  qsort(sorted, count, sizeof(double), CompareNumbers);
  double limit = MAX(-50.0, MIN(-40.0, sorted[count / 10]) + 10.0);
  free(sorted);
  for (NSUInteger i = 0; i < count; i++)
    if ([levels[i] doubleValue] > limit)
      [loud addIndex: i];
  return loud;
}

+ (NSArray<NSArray<NSNumber *> *> *)
    waitingInRecording:(NSString *)picturePath
                sounds:(NSArray<NSString *> *)soundPaths
                events:(VEInputEvents *)events
                  from:(double)from
                    to:(double)to
                  task:(VEBackgroundTask *)task
                 error:(NSError **)error
{
  int width = (int)events.pictureSize.width;
  int height = (int)events.pictureSize.height;
  if (width <= 0 || height <= 0)
    return @[];
  VEStillness *stillness = [[[VEStillness alloc]
    initWithWidth: width height: height] autorelease];
  __block NSUInteger frame = 0;
  if (![self readFile: picturePath from: from to: to
            arguments: @[ @"-map", @"0:v:0", @"-vf",
                          [NSString stringWithFormat: @"fps=%d,format=gray",
                                    kFramesPerSecond],
                          @"-f", @"rawvideo" ]
                 size: (NSUInteger)width * height task: task error: error
                piece: ^(const unsigned char *bytes) {
    [stillness addFrame: bytes atTime: from + frame / (double)kFramesPerSecond];
    frame++;
  }])
    return nil;

  /* Each moment at which something happened, as a pair too. */
  NSMutableArray<NSArray<NSNumber *> *> *busy = [NSMutableArray array];
  for (VEInputEvent *event in events.events)
    [busy addObject: @[ @(event.time), @(event.time) ]];
  int samples = (int)(kSoundRate * kSoundStep);
  for (NSString *path in soundPaths)
    {
      NSMutableArray<NSNumber *> *levels = [NSMutableArray array];
      if (![self readFile: path from: from to: to
                arguments: @[ @"-ac", @"1", @"-ar",
                              [NSString stringWithFormat: @"%d", kSoundRate],
                              @"-c:a", @"pcm_s16le", @"-f", @"s16le" ]
                     size: samples * 2 task: task error: error
                    piece: ^(const unsigned char *bytes) {
        double sum = 0.0;
        for (int i = 0; i < samples; i++)
          {
            double value =
              (int16_t)(bytes[2 * i] | bytes[2 * i + 1] << 8) / 32768.0;
            sum += value * value;
          }
        [levels addObject: @(10.0 * log10(sum / samples + 1e-10))];
      }])
        return nil;
      NSIndexSet *loud = [self loudStepsOfLevels: levels];
      for (NSUInteger i = [loud firstIndex]; i != NSNotFound;
           i = [loud indexGreaterThanIndex: i])
        [busy addObject: @[ @(from + i * kSoundStep),
                            @(from + (i + 1) * kSoundStep) ]];
    }
  [busy sortUsingComparator:
    ^NSComparisonResult(NSArray<NSNumber *> *a, NSArray<NSNumber *> *b) {
      return [a[0] compare: b[0]];
    }];

  NSMutableArray<NSArray<NSNumber *> *> *waiting = [NSMutableArray array];
  void (^add)(double, double) = ^(double begin, double end) {
    if (end - begin - kAfter - kBefore >= kShortest)
      [waiting addObject: @[ @(begin + kAfter), @(end - kBefore) ]];
  };
  for (NSArray<NSNumber *> *still in [stillness ranges])
    {
      double begin = [still[0] doubleValue], end = [still[1] doubleValue];
      for (NSArray<NSNumber *> *moment in busy)
        {
          double first = [moment[0] doubleValue];
          double last = [moment[1] doubleValue];
          if (last < begin || first > end)
            continue;
          add(begin, first);
          begin = MAX(begin, last);
        }
      add(begin, end);
    }
  return waiting;
}

@end
