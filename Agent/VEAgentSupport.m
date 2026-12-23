/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentSupport.h"

#include <math.h>
#include <string.h>

NSString * const VEAgentErrorDomain = @"VEAgentErrorDomain";
NSString * const VEAgentErrorOperationKey = @"operation";

NSError *
VEAgentError (NSInteger code, NSString *format, ...)
{
  va_list ap;
  va_start (ap, format);
  NSString *message = [[[NSString alloc] initWithFormat: format
                                              arguments: ap] autorelease];
  va_end (ap);
  return [NSError errorWithDomain: VEAgentErrorDomain
                             code: code
                         userInfo: @{ NSLocalizedDescriptionKey: message }];
}

NSError *
VEAgentOperationError (NSInteger operation, NSString *format, ...)
{
  va_list ap;
  va_start (ap, format);
  NSString *message = [[[NSString alloc] initWithFormat: format
                                              arguments: ap] autorelease];
  va_end (ap);
  return [NSError errorWithDomain: VEAgentErrorDomain
                             code: VEAgentErrorOperation
                         userInfo: @{ NSLocalizedDescriptionKey: message,
                                      VEAgentErrorOperationKey:
                                        @(operation) }];
}

NSDictionary *
VEAgentErrorObject (NSError *error)
{
  NSMutableDictionary *object = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"code": @([error code]),
       @"message": [error localizedDescription] }];
  if (![[error domain] isEqualToString: VEAgentErrorDomain])
    return object;
  NSMutableDictionary *data =
    [NSMutableDictionary dictionaryWithDictionary: [error userInfo]];
  [data removeObjectForKey: NSLocalizedDescriptionKey];
  if ([data count] > 0)
    object[@"data"] = data;
  return object;
}

BOOL
VEAgentIsBoolean (id value)
{
  if (![value isKindOfClass: [NSNumber class]])
    return NO;
  const char *type = [value objCType];
  return strcmp (type, @encode (BOOL)) == 0 || strcmp (type, "B") == 0
    || strcmp (type, "c") == 0;
}

static void
VEAppendString (NSMutableString *out, NSString *text)
{
  NSUInteger length = [text length];
  NSUInteger start = 0;
  [out appendString: @"\""];
  for (NSUInteger i = 0; i < length; i++)
    {
      unichar c = [text characterAtIndex: i];
      if (c >= 0x20 && c != '"' && c != '\\')
        continue;
      [out appendString: [text substringWithRange:
        NSMakeRange (start, i - start)]];
      start = i + 1;
      if (c == '\n')
        [out appendString: @"\\n"];
      else if (c == '\t')
        [out appendString: @"\\t"];
      else if (c < 0x20)
        [out appendFormat: @"\\u%04x", (unsigned) c];
      else
        [out appendFormat: @"\\%c", (char) c];
    }
  [out appendString: [text substringFromIndex: start]];
  [out appendString: @"\""];
}

static void
VEAppendNumber (NSMutableString *out, NSNumber *number)
{
  const char *type = [number objCType];
  if (VEAgentIsBoolean (number))
    {
      [out appendString: [number boolValue] ? @"true" : @"false"];
      return;
    }
  if (strcmp (type, "d") != 0 && strcmp (type, "f") != 0)
    {
      [out appendFormat: @"%lld", [number longLongValue]];
      return;
    }
  double value = [number doubleValue];
  if (!isfinite (value))
    [NSException raise: NSInvalidArgumentException
                format: @"JSON has no number for %g", value];
  if (value == floor (value) && fabs (value) < 1e15)
    [out appendFormat: @"%lld", (long long) value];
  else
    {
      char digits[40];
      snprintf (digits, sizeof digits, "%.10g", value);
      /* The decimal separator of the locale is a comma in German. */
      for (char *c = digits; *c != '\0'; c++)
        if (*c == ',')
          *c = '.';
      [out appendString: [NSString stringWithUTF8String: digits]];
    }
}

static void
VEAppendJSON (NSMutableString *out, id object)
{
  if (object == [NSNull null])
    [out appendString: @"null"];
  else if ([object isKindOfClass: [NSString class]])
    VEAppendString (out, object);
  else if ([object isKindOfClass: [NSNumber class]])
    VEAppendNumber (out, object);
  else if ([object isKindOfClass: [NSArray class]])
    {
      BOOL first = YES;
      [out appendString: @"["];
      for (id item in object)
        {
          if (!first)
            [out appendString: @","];
          first = NO;
          VEAppendJSON (out, item);
        }
      [out appendString: @"]"];
    }
  else if ([object isKindOfClass: [NSDictionary class]])
    {
      BOOL first = YES;
      [out appendString: @"{"];
      for (NSString *key in [[object allKeys]
             sortedArrayUsingSelector: @selector (compare:)])
        {
          if (!first)
            [out appendString: @","];
          first = NO;
          VEAppendString (out, key);
          [out appendString: @":"];
          VEAppendJSON (out, [object objectForKey: key]);
        }
      [out appendString: @"}"];
    }
  else
    [NSException raise: NSInvalidArgumentException
                format: @"%@ cannot be written as JSON", [object class]];
}

NSString *
VEAgentJSONString (id object)
{
  NSMutableString *out = [NSMutableString string];
  VEAppendJSON (out, object);
  return out;
}

id
VEAgentJSONObject (NSString *text, NSError **error)
{
  NSError *parseError = nil;
  id object = [NSJSONSerialization
    JSONObjectWithData: [text dataUsingEncoding: NSUTF8StringEncoding]
               options: NSJSONReadingAllowFragments
                 error: &parseError];
  if (object == nil && error != NULL)
    *error = VEAgentError (VEAgentErrorNoJSON, @"Not valid JSON.");
  return object;
}

NSNumber *
VEAgentRounded (double value, NSInteger places)
{
  double scale = pow (10.0, (double) places);
  return [NSNumber numberWithDouble: round (value * scale) / scale];
}

NSString *
VEAgentNumberText (double value, NSInteger places)
{
  return VEAgentJSONString (VEAgentRounded (value, places));
}
