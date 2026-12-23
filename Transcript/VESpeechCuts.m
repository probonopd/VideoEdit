/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeechCuts.h"

#import "VETranscript.h"

#include <math.h>

/* How far a cut may go from where the words say it should be. */
static const double kReach = 0.25;
/* What a cut has to be quieter by to be worth going that far, in dB. */
static const double kDistanceCost = 9.0;
/* Beside a word that stays or goes when a pause is at the other side. */
static const double kMargin = 0.06;
/* A pause is shortened by no less than this. */
static const double kLeastGain = 0.1;
/* Two cuts with less than this between them are one: nothing can be said
 * there, and a piece of a clip would be too short. */
static const double kSmallestPiece = 0.12;

@implementation VESpeechCuts
{
  VETranscript *_transcript;
  double _fps;
  double _length;
  double (^_level)(double time);
}

- (instancetype)initWithTranscript:(VETranscript *)transcript
                   framesPerSecond:(double)fps
                        filmLength:(double)length
                             level:(double (^)(double time))level
{
  self = [super init];
  if (self != nil)
    {
      _transcript = [transcript retain];
      _fps = fps;
      _length = length;
      _level = [level copy];
    }
  return self;
}

- (void)dealloc
{
  [_transcript release];
  [_level release];
  [super dealloc];
}

/* The quietest picture border between two times, rather near a third. */
- (double)placeNear:(double)ideal from:(double)from to:(double)to
{
  from = MAX(from, ideal - kReach);
  to = MIN(to, ideal + kReach);
  double best = round(ideal * _fps) / _fps, least = INFINITY;
  for (double frame = ceil(from * _fps - 1e-6); frame <= to * _fps + 1e-6;
       frame += 1.0)
    {
      double time = frame / _fps;
      double cost = kDistanceCost * fabs(time - ideal) / kReach;
      double level = _level != nil ? _level(time) : NAN;
      if (!isnan(level))
        cost += level;
      if (cost < least)
        {
          least = cost;
          best = time;
        }
    }
  return MAX(0.0, MIN(best, _length));
}

static double Middle(VETranscriptItem *item)
{
  return (item.start + item.end) / 2.0;
}

/* Where one item ends for a cut and the next begins. */
- (double)borderBetween:(VETranscriptItem *)before
                    and:(VETranscriptItem *)after
{
  if (before.isPause && after.isPause)
    return round(after.start * _fps) / _fps;
  if (before.isPause)
    return [self placeNear: after.start - kMargin
                      from: Middle(before) to: Middle(after)];
  if (after.isPause)
    return [self placeNear: before.end + kMargin
                      from: Middle(before) to: Middle(after)];
  return [self placeNear: (before.end + after.start) / 2.0
                    from: Middle(before) to: Middle(after)];
}

- (NSArray<NSArray<NSNumber *> *> *)rangesOfItems:(NSRange)items
{
  if (items.length == 0)
    return @[];
  return [self rangesOfItemGroups: @[ [NSValue valueWithRange: items] ]];
}

- (NSArray<NSArray<NSNumber *> *> *)
    rangesOfItemGroups:(NSArray<NSValue *> *)groups
{
  NSArray<VETranscriptItem *> *all = _transcript.items;
  NSMutableArray<NSArray<NSNumber *> *> *ranges = [NSMutableArray array];
  for (NSValue *group in groups)
    {
      NSRange items = [group rangeValue];
      VETranscriptItem *first = all[items.location];
      VETranscriptItem *last = all[NSMaxRange(items) - 1];
      double from = items.location > 0
        ? [self borderBetween: all[items.location - 1] and: first]
        : first.start < kSmallestPiece ? 0.0
        : [self placeNear: first.start - kMargin from: 0.0
                       to: Middle(first)];
      double to = NSMaxRange(items) < [all count]
        ? [self borderBetween: last and: all[NSMaxRange(items)]]
        : _length - last.end < kSmallestPiece ? _length
        : [self placeNear: last.end + kMargin from: Middle(last) to: _length];
      if (to > from)
        [ranges addObject: @[ @(from), @(to) ]];
    }
  return [self joined: ranges];
}

- (NSArray<NSArray<NSNumber *> *> *)
    joined:(NSArray<NSArray<NSNumber *> *> *)ranges
{
  NSArray *sorted = [ranges sortedArrayUsingComparator:
    ^NSComparisonResult(NSArray *a, NSArray *b) {
      return [a[0] compare: b[0]];
    }];
  NSMutableArray<NSArray<NSNumber *> *> *joined = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in sorted)
    {
      NSArray<NSNumber *> *last = [joined lastObject];
      if (last == nil
          || [range[0] doubleValue] - [last[1] doubleValue] > kSmallestPiece)
        {
          [joined addObject: range];
          continue;
        }
      [joined removeLastObject];
      [joined addObject: @[ last[0], @(MAX([last[1] doubleValue],
                                           [range[1] doubleValue])) ]];
    }
  return joined;
}

- (NSArray<NSNumber *> *)pausesLongerThan:(double)seconds
{
  NSMutableArray<NSNumber *> *pauses = [NSMutableArray array];
  [_transcript.items enumerateObjectsUsingBlock:
    ^(VETranscriptItem *item, NSUInteger index, BOOL *stop) {
      (void)stop;
      if (item.isPause && !item.isUnknown
          && item.duration > seconds + kLeastGain)
        [pauses addObject: @(index)];
    }];
  return pauses;
}

- (NSArray<NSArray<NSNumber *> *> *)
    rangesOfPauses:(NSArray<NSNumber *> *)pauses leaving:(double)seconds
{
  NSMutableArray<NSArray<NSNumber *> *> *ranges = [NSMutableArray array];
  for (NSNumber *index in pauses)
    {
      VETranscriptItem *pause =
        _transcript.items[[index unsignedIntegerValue]];
      if (pause.isUnknown)
        continue;
      double from =
        ceil((pause.start + seconds / 2.0) * _fps - 1e-6) / _fps;
      double to = floor((pause.end - seconds / 2.0) * _fps + 1e-6) / _fps;
      if (to - from >= kLeastGain)
        [ranges addObject: @[ @(from), @(to) ]];
    }
  return [self joined: ranges];
}

+ (double)lengthOfRanges:(NSArray<NSArray<NSNumber *> *> *)ranges
{
  double length = 0.0;
  for (NSArray<NSNumber *> *range in ranges)
    length += [range[1] doubleValue] - [range[0] doubleValue];
  return length;
}

@end
