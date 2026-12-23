/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEUploadMetadata.h"
#import "VEUploadErrors.h"
#include <math.h>

@implementation VEUploadMetadata

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _title = @"";
      _videoDescription = @"";
      _tags = [@[] retain];
      /* People & Blogs, what the web site starts with. */
      _categoryID = @"22";
      _visibility = VEUploadVisibilityPrivate;
    }
  return self;
}

- (void)dealloc
{
  [_title release];
  [_videoDescription release];
  [_tags release];
  [_categoryID release];
  [_madeForKids release];
  [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone
{
  (void)zone;
  return [[VEUploadMetadata metadataWithPlist: [self plist]] retain];
}

+ (NSArray *)categories
{
  return @[ @[ @"1", @"Film & Animation" ],
            @[ @"2", @"Autos & Vehicles" ],
            @[ @"10", @"Music" ],
            @[ @"15", @"Pets & Animals" ],
            @[ @"17", @"Sports" ],
            @[ @"19", @"Travel & Events" ],
            @[ @"20", @"Gaming" ],
            @[ @"22", @"People & Blogs" ],
            @[ @"23", @"Comedy" ],
            @[ @"24", @"Entertainment" ],
            @[ @"25", @"News & Politics" ],
            @[ @"26", @"Howto & Style" ],
            @[ @"27", @"Education" ],
            @[ @"28", @"Science & Technology" ],
            @[ @"29", @"Nonprofits & Activism" ] ];
}

+ (NSArray *)tagsFromText:(NSString *)text
{
  NSMutableArray *tags = [NSMutableArray array];
  for (NSString *piece in [text componentsSeparatedByString: @","])
    {
      NSString *tag = [piece stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if ([tag length] > 0)
        [tags addObject: tag];
    }
  return tags;
}

+ (NSUInteger)countedLengthOfTags:(NSArray *)tags
{
  NSUInteger length = 0;
  for (NSString *tag in tags)
    {
      length += [tag length];
      /* YouTube counts the quotation marks it puts around such a tag. */
      if ([tag rangeOfString: @" "].location != NSNotFound)
        length += 2;
    }
  /* And what separates two tags. */
  if ([tags count] > 1)
    length += [tags count] - 1;
  return length;
}

static BOOL HasBrackets(NSString *text)
{
  return [text rangeOfCharacterFromSet: [NSCharacterSet
    characterSetWithCharactersInString: @"<>"]].location != NSNotFound;
}

- (NSArray *)problems
{
  NSMutableArray *problems = [NSMutableArray array];
  NSString *title = [_title stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([title length] == 0)
    [problems addObject: UL(@"Give the video a title.")];
  else if ([_title length] > 100)
    [problems addObject: [NSString stringWithFormat:
      UL(@"The title has %lu characters; YouTube allows 100. Shorten it "
         @"by %lu."), (unsigned long)[_title length],
      (unsigned long)([_title length] - 100)]];
  if (HasBrackets(_title))
    [problems addObject:
      UL(@"YouTube does not allow < and > in a title. Remove them.")];

  if ([_videoDescription length] > 5000)
    [problems addObject: [NSString stringWithFormat:
      UL(@"The description has %lu characters; YouTube allows 5000. "
         @"Shorten it by %lu."), (unsigned long)[_videoDescription length],
      (unsigned long)([_videoDescription length] - 5000)]];
  if (HasBrackets(_videoDescription))
    [problems addObject:
      UL(@"YouTube does not allow < and > in a description. Remove them.")];

  NSMutableSet *seen = [NSMutableSet set];
  for (NSString *tag in _tags)
    {
      if (HasBrackets(tag))
        [problems addObject: [NSString stringWithFormat:
          UL(@"YouTube does not allow < and > in a tag. Change \"%@\"."),
          tag]];
      else if ([tag length] > 100)
        [problems addObject: [NSString stringWithFormat:
          UL(@"The tag \"%@...\" is longer than 100 characters. Shorten "
             @"it or split it with commas."), [tag substringToIndex: 20]]];
      else if ([tag length] < 2)
        [problems addObject: [NSString stringWithFormat:
          UL(@"The tag \"%@\" is a single character, which YouTube drops. "
             @"Remove it or write the word out."), tag]];
      else if ([seen containsObject: [tag lowercaseString]])
        [problems addObject: [NSString stringWithFormat:
          UL(@"The tag \"%@\" is there twice. Remove one."), tag]];
      [seen addObject: [tag lowercaseString]];
    }
  NSUInteger counted = [VEUploadMetadata countedLengthOfTags: _tags];
  if (counted > 500)
    [problems addObject: [NSString stringWithFormat:
      UL(@"The tags together have %lu characters; YouTube allows 500, "
         @"commas included. Remove some."), (unsigned long)counted]];

  BOOL known = NO;
  for (NSArray *category in [VEUploadMetadata categories])
    if ([[category objectAtIndex: 0] isEqualToString: _categoryID])
      known = YES;
  if (!known)
    [problems addObject: UL(@"Choose a category.")];

  if (_madeForKids == nil)
    [problems addObject:
      UL(@"Say whether the video is made for children: choose Yes or "
         @"No. The law asks you for this, and VideoEdit cannot decide "
         @"it for you.")];
  return problems;
}

- (NSDictionary *)videoResource
{
  if ([[self problems] count] > 0)
    [NSException raise: NSInternalInconsistencyException
                format: @"metadata with problems must never be sent"];
  static NSString * const names[] = { @"private", @"unlisted", @"public" };
  NSMutableDictionary *snippet = [NSMutableDictionary dictionary];
  [snippet setObject: _title forKey: @"title"];
  [snippet setObject: _videoDescription forKey: @"description"];
  if ([_tags count] > 0)
    [snippet setObject: _tags forKey: @"tags"];
  [snippet setObject: _categoryID forKey: @"categoryId"];
  /* Always named: left out, YouTube would publish it. */
  NSDictionary *status = @{
    @"privacyStatus": names[_visibility],
    @"selfDeclaredMadeForKids": [NSNumber numberWithBool:
                                            [_madeForKids boolValue]]
  };
  return @{ @"snippet": snippet, @"status": status };
}

- (NSDictionary *)plist
{
  NSMutableDictionary *plist = [NSMutableDictionary dictionary];
  [plist setObject: _title ?: @"" forKey: @"title"];
  [plist setObject: _videoDescription ?: @"" forKey: @"description"];
  [plist setObject: _tags ?: @[] forKey: @"tags"];
  [plist setObject: _categoryID ?: @"" forKey: @"category"];
  [plist setObject: [NSNumber numberWithInteger: _visibility]
            forKey: @"visibility"];
  if (_madeForKids != nil)
    [plist setObject: _madeForKids forKey: @"madeForKids"];
  return plist;
}

+ (instancetype)metadataWithPlist:(NSDictionary *)plist
{
  VEUploadMetadata *metadata = [[[self alloc] init] autorelease];
  metadata.title = [plist objectForKey: @"title"] ?: @"";
  metadata.videoDescription = [plist objectForKey: @"description"] ?: @"";
  metadata.tags = [plist objectForKey: @"tags"] ?: @[];
  metadata.categoryID = [plist objectForKey: @"category"] ?: @"";
  NSInteger visibility = [[plist objectForKey: @"visibility"] integerValue];
  if (visibility < VEUploadVisibilityPrivate
      || visibility > VEUploadVisibilityPublic)
    [NSException raise: NSInvalidArgumentException
                format: @"no such visibility: %ld", (long)visibility];
  metadata.visibility = (VEUploadVisibility)visibility;
  metadata.madeForKids = [plist objectForKey: @"madeForKids"];
  return metadata;
}

@end

@implementation VEUploadChapters

+ (NSString *)stampForSeconds:(double)seconds hours:(BOOL)hours
{
  long total = (long)floor(seconds);
  if (hours)
    return [NSString stringWithFormat: @"%ld:%02ld:%02ld",
                     total / 3600, total / 60 % 60, total % 60];
  return [NSString stringWithFormat: @"%ld:%02ld", total / 60, total % 60];
}

+ (NSString *)linesForNames:(NSArray *)names
                      times:(NSArray *)times
                   duration:(double)duration
                     reason:(NSString **)reason
{
  NSString *ignored = nil;
  if (reason == NULL)
    reason = &ignored;
  NSMutableArray *chapters = [NSMutableArray array];
  for (NSUInteger i = 0; i < [names count]; i++)
    {
      NSString *name = [[names objectAtIndex: i]
        stringByTrimmingCharactersInSet:
          [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      double time = [[times objectAtIndex: i] doubleValue];
      if ([name length] == 0 || time < 0.0 || time >= duration)
        continue;
      /* YouTube reads whole seconds. */
      [chapters addObject: @[ [NSNumber numberWithDouble: floor(time)],
        [[name componentsSeparatedByCharactersInSet:
            [NSCharacterSet characterSetWithCharactersInString: @"<>\n"]]
          componentsJoinedByString: @""] ]];
    }
  [chapters sortUsingComparator: ^NSComparisonResult(NSArray *a, NSArray *b) {
    return [[a objectAtIndex: 0] compare: [b objectAtIndex: 0]];
  }];
  if ([chapters count] == 0
      || [[[chapters objectAtIndex: 0] objectAtIndex: 0] doubleValue] > 0.0)
    [chapters insertObject: @[ @0.0, UL(@"Start") ] atIndex: 0];

  if ([chapters count] < 3)
    {
      *reason = UL(@"YouTube shows chapters from three on. Give at least "
                   @"two markers of the film a name (Timeline > Add Marker), "
                   @"apart from its beginning.");
      return nil;
    }
  for (NSUInteger i = 0; i < [chapters count]; i++)
    {
      double start = [[[chapters objectAtIndex: i] objectAtIndex: 0]
                       doubleValue];
      double end = i + 1 < [chapters count]
        ? [[[chapters objectAtIndex: i + 1] objectAtIndex: 0] doubleValue]
        : duration;
      if (end - start < 10.0)
        {
          *reason = [NSString stringWithFormat:
            UL(@"The chapter \"%@\" at %@ is shorter than 10 seconds, "
               @"which YouTube does not accept. Move its marker or the "
               @"next one."),
            [[chapters objectAtIndex: i] objectAtIndex: 1],
            [self stampForSeconds: start hours: duration >= 3600.0]];
          return nil;
        }
    }
  NSMutableArray *lines = [NSMutableArray array];
  for (NSArray *chapter in chapters)
    [lines addObject: [NSString stringWithFormat: @"%@ %@",
      [self stampForSeconds: [[chapter objectAtIndex: 0] doubleValue]
                      hours: duration >= 3600.0],
      [chapter objectAtIndex: 1]]];
  return [lines componentsJoinedByString: @"\n"];
}

@end
