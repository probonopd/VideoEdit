/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SRPrivate.h"

static NSString * const kText = @"text";
static NSString * const kStart = @"start";
static NSString * const kEnd = @"end";
static NSString * const kConfidence = @"confidence";
static NSString * const kLanguage = @"language";
static NSString * const kWords = @"words";

static BOOL SRIsNumber(id object)
{
  /* A property list in the old style has only strings. */
  return [object isKindOfClass: [NSNumber class]]
    || [object isKindOfClass: [NSString class]];
}

@implementation SRWord

@synthesize text = _text, start = _start, end = _end;
@synthesize confidence = _confidence;

- (instancetype)initWithText:(NSString *)text start:(double)start
                         end:(double)end confidence:(double)confidence
{
  self = [super init];
  if (self != nil)
    {
      _text = [text copy];
      _start = start;
      _end = end;
      _confidence = confidence;
    }
  return self;
}

- (void)dealloc
{
  [_text release];
  [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone
{
  (void)zone;
  return [self retain];
}

- (BOOL)isEqual:(id)other
{
  return [other isKindOfClass: [SRWord class]]
    && [[self plist] isEqual: [other plist]];
}

- (NSUInteger)hash
{
  return [_text hash];
}

- (NSString *)description
{
  return [NSString stringWithFormat: @"%@ [%.2f-%.2f]", _text, _start, _end];
}

- (NSDictionary *)plist
{
  return @{ kText: _text, kStart: @(_start), kEnd: @(_end),
            kConfidence: @(_confidence) };
}

+ (instancetype)wordWithPlist:(id)plist
{
  if (![plist isKindOfClass: [NSDictionary class]]
      || ![plist[kText] isKindOfClass: [NSString class]]
      || !SRIsNumber(plist[kStart]) || !SRIsNumber(plist[kEnd])
      || !SRIsNumber(plist[kConfidence]))
    return nil;
  return [[[self alloc] initWithText: plist[kText]
                               start: [plist[kStart] doubleValue]
                                 end: [plist[kEnd] doubleValue]
                          confidence: [plist[kConfidence] doubleValue]]
    autorelease];
}

@end

@implementation SRSegment

@synthesize text = _text, start = _start, end = _end;
@synthesize words = _words, language = _language;

- (instancetype)initWithText:(NSString *)text start:(double)start
                         end:(double)end language:(NSString *)language
                       words:(NSArray<SRWord *> *)words
{
  self = [super init];
  if (self != nil)
    {
      _text = [text copy];
      _start = start;
      _end = end;
      _language = [language copy];
      _words = [words copy];
    }
  return self;
}

- (void)dealloc
{
  [_text release];
  [_language release];
  [_words release];
  [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone
{
  (void)zone;
  return [self retain];
}

- (BOOL)isEqual:(id)other
{
  return [other isKindOfClass: [SRSegment class]]
    && [[self plist] isEqual: [other plist]];
}

- (NSUInteger)hash
{
  return [_text hash];
}

- (NSString *)description
{
  return [NSString stringWithFormat: @"%@ [%.2f-%.2f %@]", _text, _start,
                   _end, _language];
}

- (NSDictionary *)plist
{
  NSMutableArray *words = [NSMutableArray array];
  for (SRWord *word in _words)
    [words addObject: [word plist]];
  return @{ kText: _text, kStart: @(_start), kEnd: @(_end),
            kLanguage: _language, kWords: words };
}

+ (instancetype)segmentWithPlist:(id)plist
{
  if (![plist isKindOfClass: [NSDictionary class]]
      || ![plist[kText] isKindOfClass: [NSString class]]
      || ![plist[kLanguage] isKindOfClass: [NSString class]]
      || ![plist[kWords] isKindOfClass: [NSArray class]]
      || !SRIsNumber(plist[kStart]) || !SRIsNumber(plist[kEnd]))
    return nil;
  NSMutableArray *words = [NSMutableArray array];
  for (id each in plist[kWords])
    {
      SRWord *word = [SRWord wordWithPlist: each];
      if (word == nil)
        return nil;
      [words addObject: word];
    }
  return [[[self alloc] initWithText: plist[kText]
                               start: [plist[kStart] doubleValue]
                                 end: [plist[kEnd] doubleValue]
                            language: plist[kLanguage]
                               words: words] autorelease];
}

@end
