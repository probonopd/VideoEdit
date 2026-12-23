/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor+Operations.h"

/* The largest numbers that stand for "any": they say nothing. */
static const double kAnyNumber = 1000000.0;

static NSArray *Row(NSString *operation, NSString *words,
                    NSDictionary<NSString *, NSString *> *parameters)
{
  return @[ operation, words, parameters ];
}

@implementation VEAgentEditor (Brief)

/* What recordings and everyday editing need: the operation, some words on
 * it, and its parameters with some words where the name does not say it. */
+ (NSArray<NSArray *> *)everyday
{
  NSString *ranges = @"Pairs of times in the film, in order, as analyze finds "
                     @"them";
  return @[
    Row(@"addClips", @"Media from the library into the film: pictures into the "
       @"storyline, sound on a music track, or on \"track\"", @{
       @"media": @"Ids", @"at": @"The end of the storyline when left out",
       @"from": @"Of the media", @"to": @"Of the media", @"track": @"" }),
    Row(@"moveClips", @"On the storyline before or behind another clip, on "
       @"other tracks to a time", @{
       @"clips": @"", @"at": @"", @"after": @"A clip", @"before": @"A clip",
       @"track": @"" }),
    Row(@"trimClip", @"Which part of its media a clip shows; the storyline "
       @"follows", @{
       @"clip": @"", @"from": @"Of the media", @"to": @"Of the media",
       @"length": @"In the film" }),
    Row(@"splitClip", @"With \"as\": \"a\" the part behind the cut is "
       @"\"$a.right\"", @{ @"clip": @"", @"at": @"", @"as": @"" }),
    Row(@"deleteClips", @"The storyline closes up", @{
       @"clips": @"", @"closeGap": @"On other tracks" }),
    Row(@"setSpeed", @"The voice recorded with a clip goes along", @{
       @"clips": @"", @"speed": @"2 is twice as fast" }),
    Row(@"setVolume", @"Of the whole clip", @{
       @"clips": @"", @"volume": @"1 is as recorded, 0 silence" }),
    Row(@"addTitle", @"Over the film; on V1 it stands for itself", @{
       @"text": @"", @"at": @"", @"seconds": @"", @"style": @"",
       @"track": @"" }),
    Row(@"addMarker", @"With a name it is a chapter of the exported film", @{
       @"at": @"", @"name": @"" }),
    Row(@"addSubtitles", @"One at a time is shown", @{ @"subtitles": @"" }),
    Row(@"addTransition", @"At an end of clips. Those that show two clips at "
       @"once make the film shorter", @{
       @"clips": @"", @"kind": @"", @"edge": @"", @"seconds": @"" }),
    Row(@"cutPauses", @"Cuts ranges out of a storyline clip and the voice "
       @"recorded with it, or out of a voice on a sound track and all other "
       @"tracks. Room stays around the words", @{
       @"clip": @"", @"ranges": ranges,
       @"after": @"Stays after the last word",
       @"before": @"Stays before the next word" }),
    Row(@"shortenWaiting", @"Cuts out ranges in which nothing happens, or lets "
       @"them pass quickly", @{
       @"clip": @"", @"ranges": ranges, @"method": @"",
       @"speed": @"For speedUp", @"rest": @"Stays of each range" }),
    Row(@"zoomToArea", @"An area of the frame fills it for some time", @{
       @"clip": @"", @"at": @"", @"seconds": @"",
       @"area": @"Parts of the frame from its top left" }),
    Row(@"hideArea", @"A mosaic over an area, such as a password", @{
       @"clip": @"", @"from": @"", @"to": @"",
       @"area": @"Parts of the frame from its top left" }),
    Row(@"addKeystrokeCaptions", @"The shortcuts of a screen recording as "
       @"captions", @{ @"clip": @"" })
  ];
}

/* A schema without its sentences and without limits that are none. */
+ (NSDictionary *)briefSchema:(NSDictionary *)schema words:(NSString *)words
{
  NSMutableDictionary *brief =
    [NSMutableDictionary dictionaryWithDictionary: schema];
  [brief removeObjectsForKeys: @[ @"description", @"minItems",
                                  @"additionalProperties" ]];
  /* A range is a pair. */
  if (schema[@"maxItems"] != nil)
    brief[@"minItems"] = schema[@"minItems"];
  if ([schema[@"maximum"] doubleValue] >= kAnyNumber)
    [brief removeObjectForKey: @"maximum"];
  if (schema[@"items"] != nil)
    brief[@"items"] = [self briefSchema: schema[@"items"] words: @""];
  if (schema[@"properties"] != nil)
    {
      NSMutableDictionary *properties = [NSMutableDictionary dictionary];
      for (NSString *name in schema[@"properties"])
        properties[name] =
          [self briefSchema: schema[@"properties"][name] words: @""];
      brief[@"properties"] = properties;
    }
  if ([words length] > 0)
    brief[@"description"] = words;
  return brief;
}

/* The first sentence of what an operation does. */
+ (NSString *)firstSentenceOf:(NSString *)description
{
  NSRange end = [description rangeOfString: @". "];
  return end.location == NSNotFound ? description
    : [description substringToIndex: end.location + 1];
}

+ (NSDictionary *)briefEntryOf:(NSArray *)row in:(NSDictionary *)operations
{
  NSString *name = row[0];
  NSDictionary *operation = operations[name], *words = row[2];
  NSDictionary *parameters = operation[@"parameters"];
  NSMutableDictionary *properties = [NSMutableDictionary dictionary];
  properties[@"op"] = @{ @"const": name };
  for (NSString *parameter in words)
    {
      if (parameters[parameter] == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"%@ has no parameter %@", name, parameter];
      properties[parameter] = [self briefSchema: parameters[parameter]
                                          words: words[parameter]];
    }
  NSMutableArray<NSString *> *more = [NSMutableArray array];
  for (NSString *parameter in [[parameters allKeys]
         sortedArrayUsingSelector: @selector(compare:)])
    if (words[parameter] == nil && ![parameter isEqualToString: @"as"])
      [more addObject: parameter];
  NSString *text = [row[1] stringByAppendingString: @"."];
  if ([more count] > 0)
    text = [text stringByAppendingFormat: @" More: %@.",
                 [more componentsJoinedByString: @", "]];
  return @{ @"type": @"object", @"description": text,
            @"properties": properties,
            @"required": [@[ @"op" ] arrayByAddingObjectsFromArray:
                           operation[@"required"]] };
}

+ (NSArray<NSDictionary *> *)briefOperations
{
  NSMutableDictionary *others = [NSMutableDictionary dictionary];
  NSMutableArray<NSString *> *names = [NSMutableArray array];
  for (NSDictionary *operation in [self operations])
    {
      others[operation[@"op"]] = operation;
      [names addObject: operation[@"op"]];
    }
  NSMutableArray *entries = [NSMutableArray array];
  for (NSArray *row in [self everyday])
    {
      [entries addObject: [self briefEntryOf: row in: others]];
      [names removeObject: row[0]];
    }
  NSMutableArray<NSString *> *lines = [NSMutableArray array];
  for (NSString *name in names)
    [lines addObject: [NSString stringWithFormat: @"%@: %@", name,
      [self firstSentenceOf: others[name][@"description"]]]];
  [entries addObject:
    @{ @"type": @"object", @"required": @[ @"op" ],
       @"properties": @{ @"op": @{ @"enum": names } },
       @"description": [@"Ask list_choices for their parameters first.\n"
         stringByAppendingString: [lines componentsJoinedByString: @"\n"]] }];
  return entries;
}

+ (NSArray<NSDictionary *> *)operationsNamed:(NSArray *)names
                                       error:(NSError **)error
{
  NSMutableArray *entries = [NSMutableArray array];
  for (id name in names)
    {
      VEAgentOperation *operation = [self operationNamed: name error: error];
      if (operation == nil)
        return nil;
      [entries addObject: [operation entry]];
    }
  return entries;
}

@end
