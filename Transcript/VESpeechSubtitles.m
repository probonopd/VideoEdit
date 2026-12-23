/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeechSubtitles.h"

#import "VESubtitle.h"
#import "VETranscript.h"

#include <math.h>

/* What the makers of subtitles agree on, more or less. */
static const NSUInteger kLineLength = 42;
static const double kLongest = 7.0;
static const double kShortest = 1.0;
static const double kCharactersPerSecond = 17.0;
/* A subtitle does not go on over such a silence. */
static const double kSilence = 0.7;
/* It is dark for a moment between two of them. */
static const double kBetween = 0.08;
/* And it stays a little after the last word. */
static const double kAfter = 0.3;

static const double kChapterDistance = 30.0;
static const NSUInteger kLabelWords = 6;

@implementation VESpeechSubtitles

+ (NSUInteger)breakIn:(NSArray<NSString *> *)words
{
  /* The words before the break; 0 when one line is enough, NSNotFound when
   * two are not. */
  NSUInteger length = [[words componentsJoinedByString: @" "] length];
  if (length <= kLineLength || [words count] == 1)
    return 0;
  NSUInteger best = NSNotFound, first = 0;
  double least = INFINITY;
  for (NSUInteger i = 1; i < [words count]; i++)
    {
      first += [words[i - 1] length] + (i > 1 ? 1 : 0);
      NSUInteger second = length - first - 1;
      if (first > kLineLength || second > kLineLength)
        continue;
      double uneven = fabs((double)first - (double)second);
      if ([words[i - 1] hasSuffix: @","])
        uneven -= 12.0;
      /* A short upper line covers less of the picture. */
      if (first > second)
        uneven += 2.0;
      if (uneven < least)
        {
          least = uneven;
          best = i;
        }
    }
  return best;
}

+ (NSString *)linesOfWords:(NSArray<NSString *> *)words
{
  NSUInteger place = [self breakIn: words];
  if (place == 0 || place == NSNotFound)
    return [words componentsJoinedByString: @" "];
  NSString *(^part)(NSUInteger, NSUInteger) =
    ^NSString *(NSUInteger from, NSUInteger to) {
      return [[words subarrayWithRange: NSMakeRange(from, to - from)]
               componentsJoinedByString: @" "];
    };
  return [NSString stringWithFormat: @"%@\n%@", part(0, place),
                   part(place, [words count])];
}

+ (NSString *)linesOfText:(NSString *)text
{
  return [self linesOfWords: [text componentsSeparatedByString: @" "]];
}

/* What it costs to stop reading after a word that is no end. */
+ (double)costOfBreakAfter:(VETranscriptItem *)word
                    before:(VETranscriptItem *)next
{
  if (word.endsSentence)
    return 0.0;
  unichar last = [word.text characterAtIndex: [word.text length] - 1];
  if (last == ',' || last == ';' || last == ':')
    return 0.15;
  if (next.start - word.end > 0.25)
    return 0.25;
  return 0.8;
}

/* Divides words that follow each other without a silence: the way with the
 * least cost, tried from the end. */
+ (NSArray<NSValue *> *)partsOfWords:(NSArray<VETranscriptItem *> *)words
{
  NSUInteger count = [words count];
  NSArray<NSString *> *texts = [words valueForKey: @"text"];
  double *cost = malloc((count + 1) * sizeof(double));
  NSUInteger *next = malloc((count + 1) * sizeof(NSUInteger));
  cost[count] = 0.0;
  for (NSUInteger i = count; i-- > 0;)
    {
      cost[i] = INFINITY;
      next[i] = i + 1;
      NSUInteger length = 0;
      for (NSUInteger end = i + 1; end <= count; end++)
        {
          length += [texts[end - 1] length] + (end > i + 1 ? 1 : 0);
          double seconds = words[end - 1].end - words[i].start;
          NSArray *some = [texts subarrayWithRange: NSMakeRange(i, end - i)];
          if (end > i + 1 && (length > 2 * kLineLength + 1
                              || seconds > kLongest))
            break;
          if ([self breakIn: some] == NSNotFound)
            continue;
          double own = 0.3
            + (end < count ? [self costOfBreakAfter: words[end - 1]
                                             before: words[end]] : 0.0);
          /* Too short to be read, or torn into small pieces. */
          if (seconds < kShortest)
            own += 0.6;
          if (length < 15)
            own += 0.2;
          /* Each sentence rather has its own than half of the next. */
          for (NSUInteger w = i; w + 1 < end; w++)
            if (words[w].endsSentence)
              own += 0.4;
          if (own + cost[end] < cost[i])
            {
              cost[i] = own + cost[end];
              next[i] = end;
            }
        }
    }
  NSMutableArray<NSValue *> *parts = [NSMutableArray array];
  for (NSUInteger i = 0; i < count; i = next[i])
    [parts addObject:
      [NSValue valueWithRange: NSMakeRange(i, next[i] - i)]];
  free(cost);
  free(next);
  return parts;
}

+ (NSArray<VESubtitle *> *)subtitlesOfTranscript:(VETranscript *)transcript
                                      filmLength:(double)length
{
  NSMutableArray<NSArray<VETranscriptItem *> *> *shown =
    [NSMutableArray array];
  NSMutableArray<VETranscriptItem *> *run = [NSMutableArray array];
  NSArray<VETranscriptItem *> *words = [transcript words];
  for (NSUInteger i = 0; i < [words count]; i++)
    {
      [run addObject: words[i]];
      if (i + 1 < [words count]
          && words[i + 1].start - words[i].end < kSilence)
        continue;
      for (NSValue *part in [self partsOfWords: run])
        [shown addObject: [run subarrayWithRange: [part rangeValue]]];
      run = [NSMutableArray array];
    }

  NSMutableArray<VESubtitle *> *subtitles = [NSMutableArray array];
  for (NSUInteger i = 0; i < [shown count]; i++)
    {
      NSString *text = [self linesOfWords: [shown[i] valueForKey: @"text"]];
      double start = [shown[i] firstObject].start;
      double said = [shown[i] lastObject].end;
      double end = MAX(said + kAfter, start
        + MAX(kShortest, [text length] / kCharactersPerSecond));
      end = MIN(end, MAX(said, start + kLongest));
      double limit = i + 1 < [shown count]
        ? [shown[i + 1] firstObject].start - kBetween : length;
      end = MAX(MIN(end, limit), start + 0.2);
      [subtitles addObject: [VESubtitle subtitleWithStart: start end: end
                                                     text: text]];
    }
  return subtitles;
}

@end

@implementation VEChapterPlace

- (void)dealloc
{
  [_label release];
  [super dealloc];
}

+ (NSString *)labelAt:(NSUInteger)index in:(VETranscript *)transcript
{
  NSMutableArray<NSString *> *words = [NSMutableArray array];
  for (NSUInteger i = index;
       i < [transcript.items count] && [words count] < kLabelWords; i++)
    {
      VETranscriptItem *item = transcript.items[i];
      if (item.isPause)
        break;
      if (item.isRemoved)
        continue;
      [words addObject: item.text];
      if (item.endsSentence)
        break;
    }
  return [[words componentsJoinedByString: @" "]
    stringByTrimmingCharactersInSet:
      [NSCharacterSet characterSetWithCharactersInString: @".,;:!? "]];
}

+ (NSArray<VEChapterPlace *> *)placesInTranscript:(VETranscript *)transcript
                                   afterPausesOf:(double)seconds
{
  NSArray<VETranscriptItem *> *items = transcript.items;
  NSMutableArray<VEChapterPlace *> *places = [NSMutableArray array];
  double last = -INFINITY;
  for (NSUInteger i = 0; i < [items count]; i++)
    {
      if (items[i].isPause || items[i].isRemoved)
        continue;
      BOOL first = [places count] == 0;
      if (!first && (!items[i - 1].isPause || items[i - 1].isUnknown || i < 2
                     || items[i - 1].duration < seconds
                     || !items[i - 2].endsSentence
                     || items[i].start - last < kChapterDistance))
        continue;
      VEChapterPlace *place = [[VEChapterPlace new] autorelease];
      /* Players show the first chapter from the beginning. */
      place.time = first ? 0.0 : MAX(0.0, items[i].start - 0.3);
      place.label = [self labelAt: i in: transcript];
      [places addObject: place];
      last = place.time;
    }
  return places;
}

@end
