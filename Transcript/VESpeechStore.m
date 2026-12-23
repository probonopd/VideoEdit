/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeechStore.h"

#import "VESoundLevels.h"
#import "VESpeech.h"
#import "VEWaveformStore.h"

#import <sys/stat.h>

static NSString * const kSpeech = @"speech";
static NSString * const kLevels = @"levels";
static NSString * const kWanted = @"wanted";
static NSString * const kAgain = @"again";
static NSString * const kNew = @"new";

@implementation VESpeechStore
{
  /* By the path of the file it is kept in; NSNull for what is not there. */
  NSMutableDictionary<NSString *, id> *_speech;
  NSMutableDictionary<NSString *, id> *_levels;
}

+ (instancetype)sharedStore
{
  static VESpeechStore *store = nil;
  if (store == nil)
    store = [self new];
  return store;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _speech = [NSMutableDictionary new];
      _levels = [NSMutableDictionary new];
    }
  return self;
}

- (void)dealloc
{
  [_speech release];
  [_levels release];
  [super dealloc];
}

#pragma mark - Names

- (NSString *)folder
{
  return [VEWaveformStore cacheDirectoryForKind: @"Speech"];
}

/* FNV-1a, because the hash of a string may differ from one run to the
 * next. Nil when there is no such file. */
- (NSString *)nameOfFile:(NSString *)path
{
  struct stat info;
  if (path == nil || stat([path fileSystemRepresentation], &info) != 0)
    return nil;
  NSString *source = [NSString stringWithFormat: @"%@|%lld|%lld.%09ld",
    path, (long long)info.st_size, (long long)info.st_mtime,
    (long)info.st_mtim.tv_nsec];
  unsigned long long hash = 14695981039346656037ULL;
  for (const char *c = [source UTF8String]; *c != '\0'; c++)
    hash = (hash ^ (unsigned char)*c) * 1099511628211ULL;
  return [NSString stringWithFormat: @"%016llx", hash];
}

- (NSString *)placeOfFile:(NSString *)path model:(NSString *)modelID
                 language:(NSString *)language
{
  NSString *name = [self nameOfFile: path];
  if (name == nil || modelID == nil)
    return nil;
  return [[self folder] stringByAppendingPathComponent:
    [NSString stringWithFormat: @"%@+%@+%@.%@", name,
      [modelID stringByReplacingOccurrencesOfString: @"/" withString: @"_"],
      [language length] > 0 ? language : @"auto", kSpeech]];
}

- (NSString *)placeOfFile:(NSString *)path extension:(NSString *)extension
{
  NSString *name = [self nameOfFile: path];
  return name == nil ? nil : [[[self folder]
    stringByAppendingPathComponent: name]
      stringByAppendingPathExtension: extension];
}

#pragma mark - Words

- (VESpeech *)speechAtPlace:(NSString *)place
{
  if (place == nil)
    return nil;
  id known = _speech[place];
  if (known == nil)
    {
      NSData *data = [NSData dataWithContentsOfFile: place];
      if (data != nil)
        known = [VESpeech speechWithPlist:
          [NSPropertyListSerialization propertyListWithData: data options: 0
                                                     format: NULL
                                                      error: NULL]];
      _speech[place] = known ?: [NSNull null];
    }
  return known == [NSNull null] ? nil : known;
}

- (VESpeech *)ownSpeechOfFile:(NSString *)path model:(NSString *)modelID
                     language:(NSString *)language
{
  return [self speechAtPlace: [self placeOfFile: path model: modelID
                                       language: language]];
}

static double Knows(VESpeech *speech)
{
  double seconds = 0.0;
  for (NSArray<NSNumber *> *range in speech.covered)
    seconds += [range[1] doubleValue] - [range[0] doubleValue];
  return seconds;
}

- (VESpeech *)speechOfFile:(NSString *)path model:(NSString *)modelID
                  language:(NSString *)language
{
  VESpeech *own = [self ownSpeechOfFile: path model: modelID
                               language: language];
  if (own.isComplete)
    return own;
  NSString *name = [self nameOfFile: path];
  if (name == nil)
    return nil;
  VESpeech *best = own;
  NSString *begin = [name stringByAppendingString: @"+"];
  for (NSString *file in [[[NSFileManager defaultManager]
         contentsOfDirectoryAtPath: [self folder] error: NULL]
         sortedArrayUsingSelector: @selector(compare:)])
    {
      if (![file hasPrefix: begin]
          || ![[file pathExtension] isEqualToString: kSpeech])
        continue;
      VESpeech *other = [self speechAtPlace:
        [[self folder] stringByAppendingPathComponent: file]];
      if (other.isComplete)
        return other;
      if (Knows(other) > Knows(best))
        best = other;
    }
  return best;
}

- (void)keepInMemory:(VESpeech *)speech ofFile:(NSString *)path
               model:(NSString *)modelID language:(NSString *)language
{
  NSString *place = [self placeOfFile: path model: modelID
                             language: language];
  if (place != nil)
    _speech[place] = speech;
}

- (BOOL)writeSpeech:(VESpeech *)speech to:(NSString *)place
              error:(NSError **)error
{
  NSData *data = [NSPropertyListSerialization
    dataWithPropertyList: [speech plist]
                  format: NSPropertyListBinaryFormat_v1_0
                 options: 0 error: error];
  return data != nil && [data writeToFile: place
                                  options: NSDataWritingAtomic error: error];
}

- (BOOL)setSpeech:(VESpeech *)speech ofFile:(NSString *)path
            model:(NSString *)modelID language:(NSString *)language
            error:(NSError **)error
{
  [self keepInMemory: speech ofFile: path model: modelID language: language];
  NSString *place = [self placeOfFile: path model: modelID
                             language: language];
  return place != nil && [self writeSpeech: speech to: place error: error];
}

#pragma mark - Recognized again

- (NSString *)newPlaceOfFile:(NSString *)path model:(NSString *)modelID
                    language:(NSString *)language
{
  return [[self placeOfFile: path model: modelID language: language]
           stringByAppendingPathExtension: kNew];
}

- (VESpeech *)newSpeechOfFile:(NSString *)path model:(NSString *)modelID
                     language:(NSString *)language
{
  return [self speechAtPlace: [self newPlaceOfFile: path model: modelID
                                          language: language]];
}

- (BOOL)setNewSpeech:(VESpeech *)speech ofFile:(NSString *)path
               model:(NSString *)modelID language:(NSString *)language
               error:(NSError **)error
{
  NSString *place = [self newPlaceOfFile: path model: modelID
                                language: language];
  if (place == nil)
    return NO;
  _speech[place] = speech;
  return [self writeSpeech: speech to: place error: error];
}

- (void)removeSpeechOfFile:(NSString *)path extension:(NSString *)extension
                 butPlace:(NSString *)kept
{
  NSString *name = [self nameOfFile: path];
  if (name == nil)
    return;
  NSFileManager *files = [NSFileManager defaultManager];
  for (NSString *file in [files contentsOfDirectoryAtPath: [self folder]
                                                    error: NULL])
    {
      NSString *place = [[self folder] stringByAppendingPathComponent: file];
      if (![file hasPrefix: [name stringByAppendingString: @"+"]]
          || ![[file pathExtension] isEqualToString: extension]
          || [place isEqualToString: kept])
        continue;
      [files removeItemAtPath: place error: NULL];
      [_speech removeObjectForKey: place];
    }
}

- (BOOL)useNewSpeech:(VESpeech *)speech ofFile:(NSString *)path
               model:(NSString *)modelID language:(NSString *)language
               error:(NSError **)error
{
  if (![self setSpeech: speech ofFile: path model: modelID
              language: language error: error])
    return NO;
  /* Or the wrong words would come back with another model or language. */
  [self removeSpeechOfFile: path extension: kSpeech
    butPlace: [self placeOfFile: path model: modelID language: language]];
  [self forgetNewSpeechOfFile: path];
  return YES;
}

- (void)forgetNewSpeechOfFile:(NSString *)path
{
  [self removeSpeechOfFile: path extension: kNew butPlace: nil];
}

#pragma mark - Levels

- (VESoundLevels *)levelsOfFile:(NSString *)path
{
  NSString *place = [self placeOfFile: path extension: kLevels];
  if (place == nil)
    return nil;
  VESoundLevels *levels = _levels[place];
  if (levels == nil)
    {
      NSData *data = [NSData dataWithContentsOfFile: place];
      if (data == nil)
        return nil;
      levels = [[[VESoundLevels alloc] initWithData: data] autorelease];
      _levels[place] = levels;
    }
  return levels;
}

- (void)setLevels:(VESoundLevels *)levels ofFile:(NSString *)path
{
  NSString *place = [self placeOfFile: path extension: kLevels];
  if (place == nil)
    return;
  _levels[place] = levels;
  [levels.data writeToFile: place atomically: YES];
}

#pragma mark - What is still to do

- (BOOL)isWanted:(NSString *)path
{
  NSString *place = [self placeOfFile: path extension: kWanted];
  return place != nil
    && [[NSFileManager defaultManager] fileExistsAtPath: place];
}

- (void)setWanted:(BOOL)wanted file:(NSString *)path
{
  [self setMark: kWanted to: wanted file: path];
}

- (BOOL)isWantedAgain:(NSString *)path
{
  NSString *place = [self placeOfFile: path extension: kAgain];
  return place != nil
    && [[NSFileManager defaultManager] fileExistsAtPath: place];
}

- (void)setWantedAgain:(BOOL)wanted file:(NSString *)path
{
  [self setMark: kAgain to: wanted file: path];
}

- (void)setMark:(NSString *)mark to:(BOOL)wanted file:(NSString *)path
{
  NSString *place = [self placeOfFile: path extension: mark];
  if (place == nil)
    return;
  if (wanted)
    [[path dataUsingEncoding: NSUTF8StringEncoding] writeToFile: place
                                                     atomically: YES];
  else
    [[NSFileManager defaultManager] removeItemAtPath: place error: NULL];
}

@end
