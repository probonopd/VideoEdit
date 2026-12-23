/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VENumberText.h"
#import <math.h>

static NSString *chosenSeparator = nil;

@implementation VENumberText

+ (NSString *)decimalSeparator
{
  return chosenSeparator ?: _(@".");
}

+ (void)setDecimalSeparator:(NSString *)separator
{
  ASSIGNCOPY(chosenSeparator, separator);
}

+ (NSString *)stringWithFormat:(NSString *)format, ...
{
  va_list arguments;
  va_start(arguments, format);
  NSString *text = [[NSString alloc]
    initWithFormat: format
            locale: @{ NSDecimalSeparator: [self decimalSeparator] }
         arguments: arguments];
  va_end(arguments);
  return [text autorelease];
}

+ (NSNumber *)numberFromString:(NSString *)text
{
  NSScanner *scanner = [NSScanner scannerWithString:
    [text stringByReplacingOccurrencesOfString: @"," withString: @"."]];
  double number = 0.0;
  if (![scanner scanDouble: &number] || !isfinite(number))
    return nil;
  return @(number);
}

+ (double)doubleFromString:(NSString *)text
{
  return [[self numberFromString: text] doubleValue];
}

+ (NSRange)rangeOfNumberInString:(NSString *)text
                     clickedWord:(NSRange)word
{
  NSCharacterSet *digits =
    [NSCharacterSet characterSetWithCharactersInString: @"0123456789"];
  NSUInteger length = [text length];
  NSUInteger start = 0;
  while (start < length && [text characterAtIndex: start] == ' ')
    start++;
  NSUInteger end = start;
  if (end < length && ([text characterAtIndex: end] == '-'
                       || [text characterAtIndex: end] == '+'))
    end++;
  NSUInteger firstDigit = end;
  BOOL separated = NO;
  while (end < length)
    {
      unichar character = [text characterAtIndex: end];
      if ((character == '.' || character == ',') && !separated
          && end + 1 < length
          && [digits characterIsMember: [text characterAtIndex: end + 1]])
        separated = YES;
      else if (![digits characterIsMember: character])
        break;
      end++;
    }
  if (end == firstDigit)
    return word;

  /* A unit has no digits and does not begin like the ending of a file's
   * name or the next part of a time. */
  NSString *unit = [[text substringFromIndex: end]
    stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  if ([unit rangeOfCharacterFromSet: digits].location != NSNotFound
      || [unit rangeOfString: @" "].location != NSNotFound
      || ([unit length] > 0 && [@".,:-_" rangeOfString:
            [unit substringToIndex: 1]].location != NSNotFound))
    return word;
  NSRange number = NSMakeRange(start, end - start);
  return NSIntersectionRange(number, word).length > 0 ? number : word;
}

@end
