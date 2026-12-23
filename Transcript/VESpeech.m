/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeech.h"

#include <math.h>

static const double kSame = 1e-6;
/* Raise it when the meaning of the file changes. */
static const int kFormat = 1;

@implementation VESpokenWord

@synthesize text = _text;
@synthesize start = _start;
@synthesize end = _end;
@synthesize confidence = _confidence;

+ (instancetype)wordWithText:(NSString *)text start:(double)start
                         end:(double)end confidence:(double)confidence
{
  VESpokenWord *word = [[self new] autorelease];
  word->_text = [text copy];
  word->_start = start;
  word->_end = MAX(start, end);
  word->_confidence = confidence;
  return word;
}

- (void)dealloc
{
  [_text release];
  [super dealloc];
}

- (NSString *)key
{
  return [NSString stringWithFormat: @"%ld", lround(_start * 1000.0)];
}

+ (BOOL)textEndsSentence:(NSString *)text
{
  NSCharacterSet *behind =
    [NSCharacterSet characterSetWithCharactersInString: @"\"')]}\u201c\u201d\u2019\u00bb\u00ab"];
  NSUInteger end = [text length];
  while (end > 0 && [behind characterIsMember: [text characterAtIndex: end - 1]])
    end--;
  if (end == 0)
    return NO;
  NSCharacterSet *marks = [NSCharacterSet
    characterSetWithCharactersInString: @".?!\u2026\u3002\uff01\uff1f"];
  return [marks characterIsMember: [text characterAtIndex: end - 1]];
}

+ (NSString *)plainText:(NSString *)text
{
  static NSCharacterSet *kept = nil;
  if (kept == nil)
    kept = [[NSCharacterSet alphanumericCharacterSet] retain];
  NSString *small = [text lowercaseString];
  NSMutableString *plain = [NSMutableString string];
  for (NSUInteger i = 0; i < [small length]; i++)
    {
      unichar character = [small characterAtIndex: i];
      if ([kept characterIsMember: character])
        [plain appendFormat: @"%C", character];
    }
  return plain;
}

@end

@implementation VESpeech

@synthesize words = _words;
@synthesize language = _language;
@synthesize covered = _covered;
@synthesize isComplete = _complete;

- (instancetype)initWithWords:(NSArray<VESpokenWord *> *)words
                     language:(NSString *)language
                      covered:(NSArray<NSArray<NSNumber *> *> *)covered
                     complete:(BOOL)complete
{
  self = [super init];
  if (self != nil)
    {
      _words = [[words sortedArrayWithOptions: NSSortStable
                              usingComparator:
        ^NSComparisonResult(VESpokenWord *a, VESpokenWord *b) {
          return a.start < b.start ? NSOrderedAscending
            : a.start > b.start ? NSOrderedDescending : NSOrderedSame;
        }] retain];
      _language = [language copy];
      _covered = [[VESpeech joinedRanges: covered] copy];
      _complete = complete;
    }
  return self;
}

- (instancetype)init
{
  return [self initWithWords: @[] language: nil covered: @[] complete: NO];
}

- (void)dealloc
{
  [_words release];
  [_language release];
  [_covered release];
  [super dealloc];
}

/* In order, and as one where they touch. */
+ (NSArray *)joinedRanges:(NSArray<NSArray<NSNumber *> *> *)ranges
{
  NSArray *sorted = [ranges sortedArrayUsingComparator:
    ^NSComparisonResult(NSArray *a, NSArray *b) {
      return [a[0] compare: b[0]];
    }];
  NSMutableArray<NSArray<NSNumber *> *> *joined = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in sorted)
    {
      double from = [range[0] doubleValue], to = [range[1] doubleValue];
      if (to <= from)
        continue;
      NSArray<NSNumber *> *last = [joined lastObject];
      if (last != nil && from <= [last[1] doubleValue] + kSame)
        [joined replaceObjectAtIndex: [joined count] - 1
                          withObject: @[ last[0],
                            @(MAX(to, [last[1] doubleValue])) ]];
      else
        [joined addObject: @[ @(from), @(to) ]];
    }
  return joined;
}

- (VESpeech *)speechByAddingWords:(NSArray<VESpokenWord *> *)words
                         language:(NSString *)language
                             from:(double)from to:(double)to
{
  NSMutableArray<VESpokenWord *> *all = [NSMutableArray array];
  for (VESpokenWord *word in _words)
    {
      double middle = (word.start + word.end) / 2.0;
      if (middle < from || middle >= to)
        [all addObject: word];
    }
  [all addObjectsFromArray: words];
  return [[[VESpeech alloc]
    initWithWords: all language: _language ?: language
          covered: [_covered arrayByAddingObject: @[ @(from), @(to) ]]
         complete: _complete] autorelease];
}

- (VESpeech *)completeSpeech
{
  return [[[VESpeech alloc] initWithWords: _words language: _language
                                  covered: _covered complete: YES] autorelease];
}

- (NSArray<NSArray<NSNumber *> *> *)missingInLength:(double)length
{
  if (_complete)
    return @[];
  NSMutableArray *missing = [NSMutableArray array];
  double reached = 0.0;
  for (NSArray<NSNumber *> *range in _covered)
    {
      double from = MIN([range[0] doubleValue], length);
      if (from > reached + kSame)
        [missing addObject: @[ @(reached), @(from) ]];
      reached = MAX(reached, [range[1] doubleValue]);
    }
  if (length > reached + kSame)
    [missing addObject: @[ @(reached), @(length) ]];
  return missing;
}

- (NSUInteger)indexOfWordAtTime:(double)time
{
  /* Words follow each other, so their ends are in order as well. */
  NSUInteger low = 0, high = [_words count];
  while (low < high)
    {
      NSUInteger middle = (low + high) / 2;
      if ([_words[middle] end] <= time)
        low = middle + 1;
      else
        high = middle;
    }
  return low;
}

+ (instancetype)speechWithPlist:(id)plist
{
  if (![plist isKindOfClass: [NSDictionary class]]
      || [plist[@"format"] intValue] != kFormat
      || ![plist[@"words"] isKindOfClass: [NSArray class]]
      || ![plist[@"covered"] isKindOfClass: [NSArray class]])
    return nil;
  NSMutableArray<VESpokenWord *> *words = [NSMutableArray array];
  for (NSArray *entry in plist[@"words"])
    {
      if (![entry isKindOfClass: [NSArray class]] || [entry count] != 4
          || ![entry[0] isKindOfClass: [NSString class]])
        return nil;
      [words addObject:
        [VESpokenWord wordWithText: entry[0] start: [entry[1] doubleValue]
                               end: [entry[2] doubleValue]
                        confidence: [entry[3] doubleValue]]];
    }
  for (NSArray *range in plist[@"covered"])
    if (![range isKindOfClass: [NSArray class]] || [range count] != 2)
      return nil;
  NSString *language = plist[@"language"];
  return [[[self alloc] initWithWords: words
                             language: [language length] > 0 ? language : nil
                              covered: plist[@"covered"]
                             complete: [plist[@"complete"] boolValue]]
           autorelease];
}

- (NSDictionary *)plist
{
  NSMutableArray *words = [NSMutableArray arrayWithCapacity: [_words count]];
  for (VESpokenWord *word in _words)
    [words addObject: @[ word.text, @(word.start), @(word.end),
                         @(word.confidence) ]];
  return @{ @"format": @(kFormat), @"words": words, @"covered": _covered,
            @"language": _language ?: @"", @"complete": @(_complete) };
}

@end
