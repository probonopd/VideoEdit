/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETranscript.h"

#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProject+Speech.h"
#import "VESpeech.h"
#import "VETimeline.h"
#import "VETrack.h"

#include <math.h>

const double VEShownPause = 1.0;

/* A shorter one in the middle of a sentence is only a hesitation. */
static const double kParagraphPause = 2.0;

/* The same word from two microphones is not heard at exactly the same
 * time. */
static const double kSameMoment = 0.35;
/* What is said again comes within so many sentences and seconds. */
static const NSUInteger kRetakeSentences = 4;
static const double kRetakeSeconds = 45.0;
/* The part of the words that two attempts have in common. */
static const double kRetakeAlike = 0.72;
/* Fewer words come again by chance. */
static const NSUInteger kRetakeWords = 4;
static const NSUInteger kBrokenOffWords = 3;

/* How far a correction may go to its word after a file was recognized again,
 * in seconds. One that takes a word out only goes to about the same place: at
 * the wrong word it would do harm. */
static const double kNearWord = 1.0;
static const double kSameWord = 0.25;

@implementation VETranscriptItem
{
@public
  BOOL _isPause, _isCorrected, _isUnknown, _isRemoved, _endsSentence;
  NSString *_text, *_recognizedText, *_clipID, *_assetID, *_key;
  double _start, _end, _confidence, _sourceStart, _sourceEnd;
}

@synthesize isPause = _isPause;
@synthesize text = _text;
@synthesize start = _start;
@synthesize end = _end;
@synthesize confidence = _confidence;
@synthesize clipID = _clipID;
@synthesize assetID = _assetID;
@synthesize key = _key;
@synthesize sourceStart = _sourceStart;
@synthesize sourceEnd = _sourceEnd;
@synthesize isCorrected = _isCorrected;
@synthesize isRemoved = _isRemoved;
@synthesize recognizedText = _recognizedText;
@synthesize isUnknown = _isUnknown;
@synthesize endsSentence = _endsSentence;

- (void)dealloc
{
  [_text release];
  [_recognizedText release];
  [_clipID release];
  [_assetID release];
  [_key release];
  [super dealloc];
}

- (double)duration
{
  return _end - _start;
}

@end

@implementation VETranscript
{
  NSArray<VETranscriptItem *> *_items;
  NSString *_language;
}

@synthesize items = _items;
@synthesize language = _language;

#pragma mark - Making it

+ (NSDictionary<NSString *, NSArray<NSString *> *> *)
    corrections:(NSDictionary<NSString *, NSString *> *)corrections
       inSpeech:(VESpeech *)speech
{
  NSMutableDictionary<NSString *, NSArray<NSString *> *> *found =
    [NSMutableDictionary dictionary];
  if ([corrections count] == 0)
    return found;
  NSArray<VESpokenWord *> *words = speech.words;
  for (VESpokenWord *word in words)
    if (corrections[[word key]] != nil)
      found[[word key]] = @[ [word key], corrections[[word key]] ];
  /* Before that the right word may still come. */
  if (!speech.isComplete || [found count] == [corrections count])
    return found;
  for (NSString *key in [[corrections allKeys] sortedArrayUsingComparator:
         ^NSComparisonResult(NSString *a, NSString *b) {
           return [@([a doubleValue]) compare: @([b doubleValue])];
         }])
    {
      if (found[key] != nil)
        continue;
      double time = [key doubleValue] / 1000.0;
      double least = [corrections[key] length] > 0 ? kNearWord : kSameWord;
      VESpokenWord *nearest = nil;
      for (VESpokenWord *word in words)
        if (fabs(word.start - time) < least && found[[word key]] == nil)
          {
            nearest = word;
            least = fabs(word.start - time);
          }
      if (nearest != nil)
        found[[nearest key]] = @[ key, corrections[key] ];
    }
  return found;
}

/* The words of one clip, in the order of the film. */
- (void)addWordsOfClip:(VEClip *)clip speech:(VESpeech *)speech
           corrections:(NSDictionary<NSString *, NSArray *> *)corrections
                    to:(NSMutableArray<VETranscriptItem *> *)words
{
  double rate = [clip mediaSecondsPerSecond];
  NSArray<VESpokenWord *> *spoken = speech.words;
  for (NSUInteger i = [speech indexOfWordAtTime: clip.sourceIn];
       i < [spoken count]; i++)
    {
      VESpokenWord *word = spoken[i];
      if (word.start >= clip.sourceOut)
        break;
      double middle = (word.start + word.end) / 2.0;
      if (middle < clip.sourceIn || middle >= clip.sourceOut)
        continue;
      NSString *key = corrections[[word key]][0] ?: [word key];
      NSString *correction = corrections[[word key]][1];
      BOOL removed = correction != nil && [correction length] == 0;
      double from = MAX(word.start, clip.sourceIn);
      double to = MIN(word.end, clip.sourceOut);
      VETranscriptItem *item = [[VETranscriptItem new] autorelease];
      item->_text = [(removed ? nil : correction) ?: word.text copy];
      item->_recognizedText = [word.text copy];
      item->_isRemoved = removed;
      item->_isCorrected = correction != nil;
      item->_confidence = correction != nil ? 1.0 : word.confidence;
      item->_clipID = [clip.uniqueID copy];
      item->_assetID = [clip.assetID copy];
      item->_key = [key copy];
      item->_sourceStart = word.start;
      item->_sourceEnd = word.end;
      item->_start = clip.timelineStart + (clip.isReversed
        ? clip.sourceOut - to : from - clip.sourceIn) / rate;
      item->_end = item->_start + (to - from) / rate;
      item->_endsSentence = !removed && [VESpokenWord textEndsSentence: item->_text];
      [words addObject: item];
    }
}

/* Where something may be said that was not recognized: pairs of seconds of the
 * film. Without any speech that is all of the clip. */
- (void)addUnknownOfClip:(VEClip *)clip speech:(VESpeech *)speech
                      to:(NSMutableArray<NSArray<NSNumber *> *> *)unknown
{
  double rate = [clip mediaSecondsPerSecond];
  for (NSArray<NSNumber *> *range in
         speech != nil ? [speech missingInLength: clip.sourceOut]
                       : @[ @[ @(clip.sourceIn), @(clip.sourceOut) ] ])
    {
      double from = MAX([range[0] doubleValue], clip.sourceIn);
      double to = MIN([range[1] doubleValue], clip.sourceOut);
      if (to <= from)
        continue;
      double start = clip.timelineStart + (clip.isReversed
        ? clip.sourceOut - to : from - clip.sourceIn) / rate;
      [unknown addObject: @[ @(start), @(start + (to - from) / rate) ]];
    }
}

/* What one microphone and the other have both heard is said once. */
- (NSArray<VETranscriptItem *> *)wordsWithoutEchoes:
    (NSArray<VETranscriptItem *> *)words
{
  NSMutableArray<VETranscriptItem *> *kept = [NSMutableArray array];
  for (VETranscriptItem *word in words)
    {
      if (word->_isRemoved)
        {
          [kept addObject: word];
          continue;
        }
      BOOL echo = NO;
      NSString *plain = nil;
      for (NSInteger i = (NSInteger)[kept count] - 1; i >= 0 && !echo; i--)
        {
          VETranscriptItem *before = kept[i];
          if (word->_start - before->_start > kSameMoment)
            break;
          if (before->_isRemoved
              || [before->_clipID isEqualToString: word->_clipID])
            continue;
          if (plain == nil)
            plain = [VESpokenWord plainText: word->_text];
          echo = [[VESpokenWord plainText: before->_text]
                   isEqualToString: plain];
        }
      if (!echo)
        [kept addObject: word];
    }
  return kept;
}

- (VETranscriptItem *)pauseFrom:(double)from to:(double)to
                        unknown:(NSArray<NSArray<NSNumber *> *> *)unknown
{
  if (to - from < VEShownPause)
    return nil;
  VETranscriptItem *pause = [[VETranscriptItem new] autorelease];
  pause->_isPause = YES;
  pause->_text = @"";
  pause->_start = from;
  pause->_end = to;
  pause->_confidence = 1.0;
  for (NSArray<NSNumber *> *range in unknown)
    if ([range[0] doubleValue] < to - 0.05
        && [range[1] doubleValue] > from + 0.05)
      pause->_isUnknown = YES;
  return pause;
}

- (instancetype)initWithProject:(VEProject *)project
                         speech:(NSDictionary<NSString *, VESpeech *> *)speech
{
  self = [super init];
  if (self == nil)
    return nil;
  NSMutableArray<VETranscriptItem *> *words = [NSMutableArray array];
  NSMutableArray<NSArray<NSNumber *> *> *unknown = [NSMutableArray array];
  NSCountedSet<NSString *> *languages = [NSCountedSet set];
  NSUInteger clips = 0;
  for (VEClip *clip in [project clipsHeard])
    {
      VESpeech *said = speech[clip.assetID];
      if (said == nil)
        {
          [self addUnknownOfClip: clip speech: nil to: unknown];
          continue;
        }
      clips++;
      NSUInteger before = [words count];
      [self addWordsOfClip: clip speech: said
               corrections: [VETranscript
        corrections: project.spokenCorrections[clip.assetID] inSpeech: said]
                        to: words];
      [self addUnknownOfClip: clip speech: said to: unknown];
      if (said.language != nil)
        for (NSUInteger i = before; i < [words count]; i++)
          [languages addObject: said.language];
    }
  [words sortWithOptions: NSSortStable
         usingComparator: ^NSComparisonResult(VETranscriptItem *a,
                                              VETranscriptItem *b) {
    return a->_start < b->_start ? NSOrderedAscending
      : a->_start > b->_start ? NSOrderedDescending : NSOrderedSame;
  }];

  NSArray<VETranscriptItem *> *heard =
    clips > 1 ? [self wordsWithoutEchoes: words] : words;
  NSMutableArray<VETranscriptItem *> *items = [NSMutableArray array];
  double reached = 0.0;
  for (VETranscriptItem *word in heard)
    {
      VETranscriptItem *pause = [self pauseFrom: reached to: word->_start
                                        unknown: unknown];
      if (pause != nil)
        [items addObject: pause];
      [items addObject: word];
      reached = MAX(reached, word->_end);
    }
  if (clips > 0)
    {
      VETranscriptItem *pause =
        [self pauseFrom: reached to: [project.timeline totalDuration]
                unknown: unknown];
      if (pause != nil)
        [items addObject: pause];
    }
  _items = [items copy];

  for (NSString *language in languages)
    if (_language == nil || [languages countForObject: language]
          > [languages countForObject: _language])
      {
        [_language release];
        _language = [language copy];
      }
  return self;
}

- (void)dealloc
{
  [_items release];
  [_language release];
  [super dealloc];
}

#pragma mark - Reading it

- (NSArray<VETranscriptItem *> *)words
{
  NSMutableArray<VETranscriptItem *> *words = [NSMutableArray array];
  for (VETranscriptItem *item in _items)
    if (!item->_isPause && !item->_isRemoved)
      [words addObject: item];
  return words;
}

- (NSUInteger)indexOfItemAtTime:(double)time
{
  NSUInteger low = 0, high = [_items count];
  while (low < high)
    {
      NSUInteger middle = (low + high) / 2;
      if ([_items[middle] start] <= time)
        low = middle + 1;
      else
        high = middle;
    }
  return low == 0 ? NSNotFound : low - 1;
}

/* A correction can be several words. */
+ (NSArray<NSString *> *)plainWordsOf:(NSString *)text
{
  NSMutableArray<NSString *> *plain = [NSMutableArray array];
  for (NSString *part in [text componentsSeparatedByCharactersInSet:
         [NSCharacterSet whitespaceAndNewlineCharacterSet]])
    {
      NSString *word = [VESpokenWord plainText: part];
      if ([word length] > 0)
        [plain addObject: word];
    }
  return plain;
}

+ (BOOL)words:(NSArray<VESpokenWord *> *)words containText:(NSString *)text
{
  VETranscript *heard = [[VETranscript new] autorelease];
  heard->_items = [words copy];
  return [[heard rangesOfText: text] count] > 0;
}

- (NSArray<NSValue *> *)rangesOfText:(NSString *)text
{
  NSArray<NSString *> *wanted = [VETranscript plainWordsOf: text];
  NSUInteger count = [wanted count];
  if (count == 0)
    return @[];
  NSMutableArray<NSString *> *plain = [NSMutableArray array];
  NSMutableArray<NSNumber *> *places = [NSMutableArray array];
  for (NSUInteger i = 0; i < [_items count]; i++)
    {
      id item = _items[i];
      if ([item isKindOfClass: [VETranscriptItem class]] && [item isRemoved])
        continue;
      for (NSString *word in [VETranscript plainWordsOf: [item text]])
        {
          [plain addObject: word];
          [places addObject: @(i)];
        }
    }
  NSMutableArray<NSValue *> *found = [NSMutableArray array];
  for (NSUInteger i = 0; i + count <= [plain count]; i++)
    {
      BOOL fits = YES;
      for (NSUInteger k = 0; k < count && fits; k++)
        if (count == 1)
          fits = [plain[i] rangeOfString: wanted[0]].length > 0;
        else if (k + 1 == count)
          fits = [plain[i + k] hasPrefix: wanted[k]];
        else
          fits = [plain[i + k] isEqualToString: wanted[k]];
      if (!fits)
        continue;
      NSUInteger first = [places[i] unsignedIntegerValue];
      NSUInteger last = [places[i + count - 1] unsignedIntegerValue];
      NSRange range = NSMakeRange(first, last - first + 1);
      if (!NSEqualRanges([[found lastObject] rangeValue], range))
        [found addObject: [NSValue valueWithRange: range]];
    }
  return found;
}

#pragma mark - Sentences

- (BOOL)paragraphBeginsAtIndex:(NSUInteger)index
{
  if (index < 1 || index >= [_items count] || [_items[index] isPause]
      || [_items[index] isRemoved])
    return NO;
  VETranscriptItem *before = _items[index - 1];
  if (!before.isPause)
    return before.endsSentence
      && ![before.clipID isEqualToString: [_items[index] clipID]];
  if (index < 2)
    return NO;
  return [_items[index - 1] duration] >= kParagraphPause
    || [_items[index - 2] endsSentence];
}

- (NSArray<NSValue *> *)sentences
{
  NSMutableArray<NSValue *> *sentences = [NSMutableArray array];
  NSUInteger begin = NSNotFound;
  for (NSUInteger i = 0; i < [_items count]; i++)
    {
      VETranscriptItem *item = _items[i];
      if (item->_isPause || item->_isRemoved)
        continue;
      if (begin == NSNotFound)
        begin = i;
      NSUInteger next = i + 1;
      while (next < [_items count] && [_items[next] isRemoved])
        next++;
      BOOL ends = item->_endsSentence || next == [_items count]
        || [_items[next] isPause];
      if (ends)
        {
          [sentences addObject:
            [NSValue valueWithRange: NSMakeRange(begin, i - begin + 1)]];
          begin = NSNotFound;
        }
    }
  return sentences;
}

- (NSRange)sentenceAtIndex:(NSUInteger)index
{
  for (NSValue *sentence in [self sentences])
    if (NSLocationInRange(index, [sentence rangeValue]))
      return [sentence rangeValue];
  return NSMakeRange(index, index < [_items count] ? 1 : 0);
}

- (NSString *)textOfItems:(NSRange)range
{
  NSMutableString *text = [NSMutableString string];
  for (NSUInteger i = range.location;
       i < NSMaxRange(range) && i < [_items count]; i++)
    {
      if ([_items[i] isPause] || [_items[i] isRemoved])
        continue;
      if ([text length] > 0)
        [text appendString: [self paragraphBeginsAtIndex: i] ? @"\n" : @" "];
      [text appendString: [_items[i] text]];
    }
  return text;
}

#pragma mark - Retakes

static NSUInteger CommonWords(NSArray<NSString *> *a, NSArray<NSString *> *b)
{
  NSUInteger width = [b count] + 1;
  NSUInteger *row = calloc(width, sizeof(NSUInteger));
  for (NSString *word in a)
    {
      NSUInteger diagonal = 0;
      for (NSUInteger k = 1; k < width; k++)
        {
          NSUInteger above = row[k];
          row[k] = [word isEqualToString: b[k - 1]] ? diagonal + 1
                                                    : MAX(above, row[k - 1]);
          diagonal = above;
        }
    }
  NSUInteger common = row[width - 1];
  free(row);
  return common;
}

static BOOL SaysAgain(NSArray<NSString *> *first, NSArray<NSString *> *second,
                      BOOL next)
{
  NSUInteger longer = MAX([first count], [second count]);
  if (MIN([first count], [second count]) >= kRetakeWords
      && CommonWords(first, second) >= kRetakeAlike * longer)
    return YES;
  /* Broken off, and begun again right away. The last word of it may be only
   * the half of one. */
  if (!next || [first count] < kBrokenOffWords
      || [second count] < [first count])
    return NO;
  NSUInteger same = 0;
  while (same < [first count] && [first[same] isEqualToString: second[same]])
    same++;
  return same >= kBrokenOffWords && same + 1 >= [first count];
}

- (NSArray<NSArray<NSValue *> *> *)retakes
{
  NSArray<NSValue *> *sentences = [self sentences];
  NSUInteger count = [sentences count];
  NSMutableArray<NSArray<NSString *> *> *plain = [NSMutableArray array];
  for (NSValue *sentence in sentences)
    [plain addObject: [VETranscript plainWordsOf:
      [self textOfItems: [sentence rangeValue]]]];

  NSMutableArray<NSMutableArray<NSValue *> *> *groups = [NSMutableArray array];
  NSMutableDictionary<NSNumber *, NSMutableArray<NSValue *> *> *groupOf =
    [NSMutableDictionary dictionary];
  for (NSUInteger i = 0; i < count; i++)
    for (NSUInteger k = i + 1; k < count && k <= i + kRetakeSentences; k++)
      {
        double apart = [_items[[sentences[k] rangeValue].location] start]
          - [_items[[sentences[i] rangeValue].location] start];
        if (apart > kRetakeSeconds)
          break;
        if (groupOf[@(k)] != nil || !SaysAgain(plain[i], plain[k], k == i + 1))
          continue;
        NSMutableArray<NSValue *> *group = groupOf[@(i)];
        if (group == nil)
          {
            group = [NSMutableArray arrayWithObject: sentences[i]];
            groupOf[@(i)] = group;
            [groups addObject: group];
          }
        [group addObject: sentences[k]];
        groupOf[@(k)] = group;
      }
  return groups;
}

@end
