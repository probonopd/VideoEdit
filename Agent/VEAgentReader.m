/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentReaderPrivate.h"

#import "VEBuildOptions.h"
#if VE_SPEECH
#import "VEAgentReader+Transcript.h"
#endif

#import "VETimecode.h"

#include <math.h>

NSNumber *VEAgentTime (double seconds)
{
  return VEAgentRounded (seconds, 3);
}

NSNumber *VEAgentValue (double value)
{
  return VEAgentRounded (value, 4);
}

NSError *VEAgentWrong (NSString *format, ...)
{
  va_list arguments;
  va_start (arguments, format);
  NSString *text = [[[NSString alloc] initWithFormat: format
                                           arguments: arguments] autorelease];
  va_end (arguments);
  return VEAgentError (VEAgentErrorParameters, @"%@", text);
}

#pragma mark - Schemas

NSDictionary *VEAgentTimeSchema (NSString *description)
{
  return @{ @"type": @[ @"number", @"string" ], @"minimum": @0,
            @"description": [description stringByAppendingString:
              @" Seconds, or timecode HH:MM:SS:FF."] };
}

NSDictionary *VEAgentWordSchema (NSArray<NSString *> *words,
                                 NSString *description)
{
  return @{ @"type": @"string", @"enum": words,
            @"description": description };
}

NSDictionary *VEAgentNumberSchema (NSString *type, double minimum,
                                   double maximum, NSString *description)
{
  return @{ @"type": type, @"minimum": VEAgentValue (minimum),
            @"maximum": VEAgentValue (maximum), @"description": description };
}

NSDictionary *VEAgentTextSchema (NSString *description)
{
  return @{ @"type": @"string", @"description": description };
}

NSDictionary *VEAgentParameters (NSDictionary *properties,
                                 NSArray<NSString *> *required)
{
  NSMutableDictionary *schema = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"type": @"object", @"properties": properties,
       @"additionalProperties": @NO }];
  if ([required count] > 0)
    schema[@"required"] = required;
  return schema;
}

/* A number with what the schema says of it; nil and an error otherwise. */
static NSNumber *CheckedNumber (id value, NSString *name,
                                NSDictionary *schema, NSError **error)
{
  BOOL whole = [schema[@"type"] isEqual: @"integer"];
  if (![value isKindOfClass: [NSNumber class]] || VEAgentIsBoolean (value)
      || (whole && [value doubleValue] != floor ([value doubleValue])))
    {
      *error = VEAgentWrong (@"\"%@\" must be a %@.", name,
                             whole ? @"whole number" : @"number");
      return nil;
    }
  NSNumber *least = schema[@"minimum"], *most = schema[@"maximum"];
  if ((least != nil && [value doubleValue] < [least doubleValue])
      || (most != nil && [value doubleValue] > [most doubleValue]))
    {
      *error = VEAgentWrong (@"\"%@\" is %@ and must be from %@ to %@.",
                             name, value, least, most);
      return nil;
    }
  return value;
}

static NSNumber *CheckedTime (id value, NSString *name, double fps,
                              NSError **error)
{
  double seconds = -1.0;
  if ([value isKindOfClass: [NSNumber class]] && !VEAgentIsBoolean (value))
    seconds = [value doubleValue];
  else if ([value isKindOfClass: [NSString class]])
    seconds = [VETimecode secondsFromString: value fps: fps];
  if (seconds >= 0.0)
    return @(seconds);
  *error = VEAgentWrong (@"\"%@\" must be a time: seconds from 0, or timecode "
                         @"\"HH:MM:SS:FF\".", name);
  return nil;
}

#pragma mark -

@implementation VEAgentReader

+ (NSArray<NSDictionary *> *)methods
{
  static NSArray *methods = nil;
  if (methods == nil)
    {
      NSMutableArray *all = [NSMutableArray array];
      [all addObjectsFromArray: [self filmMethods]];
      [all addObjectsFromArray: [self clipMethods]];
      [all addObjectsFromArray: [self choiceMethods]];
      [all addObjectsFromArray: [self analyzeMethods]];
      [all addObjectsFromArray: [self pictureMethods]];
#if VE_SPEECH
      [all addObjectsFromArray: [self transcriptMethods]];
#endif
      methods = [all copy];
    }
  return methods;
}

+ (id)callMethod:(NSString *)method
          params:(NSDictionary *)params
        document:(VideoDocument *)document
           error:(NSError **)error
{
  NSError *problem = nil;
  id answer = nil;
  NSDictionary *found = nil;
  for (NSDictionary *entry in [self methods])
    if ([entry[@"name"] isEqual: method])
      found = entry;
  if (found == nil)
    problem = VEAgentError (VEAgentErrorUnknownMethod,
                            @"There is no method \"%@\".", method);
  else if (document.project == nil)
    problem = VEAgentError (VEAgentErrorNoFilm, @"No film is open.");
  else
    {
      NSDictionary *checked =
        [self checkedParams: params ?: @{} schema: found[@"inputSchema"]
                        fps: document.project.settings.fps error: &problem];
      if (checked != nil)
        {
          SEL selector = NSSelectorFromString (
            [method stringByAppendingString: @":document:error:"]);
          id (*call)(id, SEL, NSDictionary *, VideoDocument *, NSError **) =
            (void *)[self methodForSelector: selector];
          answer = call (self, selector, checked, document, &problem);
        }
    }
  if (answer == nil && error != NULL)
    *error = problem;
  return answer;
}

@end

@implementation VEAgentReader (Shared)

+ (id)checkedValue:(id)value name:(NSString *)name
            schema:(NSDictionary *)schema fps:(double)fps
             error:(NSError **)error
{
  id type = schema[@"type"];
  if ([type isKindOfClass: [NSArray class]])
    return CheckedTime (value, name, fps, error);
  if ([type isEqual: @"object"])
    {
      if ([value isKindOfClass: [NSDictionary class]])
        return [self checkedParams: value schema: schema fps: fps
                             error: error];
      *error = VEAgentWrong (@"\"%@\" must be an object with %@.", name,
        [[[schema[@"properties"] allKeys]
           sortedArrayUsingSelector: @selector (compare:)]
           componentsJoinedByString: @", "]);
      return nil;
    }
  if ([type isEqual: @"array"])
    {
      if (![value isKindOfClass: [NSArray class]] || [value count] == 0)
        {
          *error = VEAgentWrong (@"\"%@\" must be a list that is not empty.",
                                 name);
          return nil;
        }
      NSMutableArray *checked = [NSMutableArray array];
      for (id item in value)
        {
          id good = [self checkedValue: item name: name
                                schema: schema[@"items"] fps: fps
                                 error: error];
          if (good == nil)
            return nil;
          [checked addObject: good];
        }
      return checked;
    }
  if (![type isEqual: @"string"])
    return CheckedNumber (value, name, schema, error);

  if (![value isKindOfClass: [NSString class]])
    {
      *error = VEAgentWrong (@"\"%@\" must be a text.", name);
      return nil;
    }
  NSArray *words = schema[@"enum"];
  if (words != nil && ![words containsObject: value])
    {
      *error = VEAgentWrong (@"\"%@\" is \"%@\" and must be one of: %@.",
                             name, value,
                             [words componentsJoinedByString: @", "]);
      return nil;
    }
  return value;
}

+ (NSDictionary *)checkedParams:(NSDictionary *)params
                         schema:(NSDictionary *)schema
                            fps:(double)fps
                          error:(NSError **)error
{
  if (![params isKindOfClass: [NSDictionary class]])
    {
      *error = VEAgentWrong (@"The params must be an object.");
      return nil;
    }
  NSDictionary *properties = schema[@"properties"];
  NSMutableDictionary *checked = [NSMutableDictionary dictionary];
  for (NSString *name in [[params allKeys]
                           sortedArrayUsingSelector: @selector (compare:)])
    {
      if (properties[name] == nil)
        {
          NSArray *known = [[properties allKeys]
            sortedArrayUsingSelector: @selector (compare:)];
          *error = VEAgentWrong (@"There is no parameter \"%@\"; there %@.",
            name, [known count] == 0 ? @"are none here"
              : [@"are: " stringByAppendingString:
                  [known componentsJoinedByString: @", "]]);
          return nil;
        }
      id value = [self checkedValue: params[name] name: name
                             schema: properties[name] fps: fps error: error];
      if (value == nil)
        return nil;
      checked[name] = value;
    }
  for (NSString *name in schema[@"required"])
    if (checked[name] == nil)
      {
        *error = VEAgentWrong (@"\"%@\" is missing.", name);
        return nil;
      }
  return checked;
}

+ (BOOL)range:(double *)from to:(double *)to ofParams:(NSDictionary *)params
     document:(VideoDocument *)document error:(NSError **)error
{
  double length = [document.project.timeline totalDuration];
  *from = [params[@"from"] doubleValue];
  *to = params[@"to"] == nil ? length : [params[@"to"] doubleValue];
  if (length <= 0.0)
    {
      *error = VEAgentError (VEAgentErrorOperation, @"The film is empty.");
      return NO;
    }
  /* A length that was rounded for an answer is the end as well. */
  if (*to > length && *to < length + 0.001)
    *to = length;
  if (*to > length || *from >= *to)
    {
      *error = VEAgentWrong (
        @"The range from %@ to %@ must lie in the film, which is %@ seconds "
        @"long, and end after it begins.", VEAgentTime (*from),
        VEAgentTime (*to), VEAgentTime (length));
      return NO;
    }
  return YES;
}

+ (VEClip *)clipOfParams:(NSDictionary *)params
                document:(VideoDocument *)document error:(NSError **)error
{
  VEClip *clip = [document.project.timeline clipWithID: params[@"clip"]];
  if (clip == nil)
    *error = VEAgentWrong (@"There is no clip \"%@\"; getTimeline lists the "
                           @"clips with their ids.", params[@"clip"]);
  return clip;
}

@end
