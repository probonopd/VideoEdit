/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESubtitleFile.h"
#import "VESubtitle.h"

/* "hh:mm:ss,mmm" as seconds, or a negative number when the stamp is not
 * one; nothing is guessed at. */
static double VETimeFromStamp(NSString *stamp)
{
  NSString *trimmed = [stamp stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceCharacterSet]];
  NSArray<NSString *> *parts = [trimmed componentsSeparatedByString: @":"];
  if ([parts count] != 3)
    return -1.0;

  NSString *seconds = [[parts lastObject]
    stringByReplacingOccurrencesOfString: @"," withString: @"."];
  NSCharacterSet *digits =
    [NSCharacterSet characterSetWithCharactersInString: @"0123456789."];
  for (NSString *part in @[ parts[0], parts[1], seconds ])
    if ([part length] == 0
        || [part rangeOfCharacterFromSet:
              [digits invertedSet]].location != NSNotFound)
      return -1.0;

  return [parts[0] doubleValue] * 3600.0 + [parts[1] doubleValue] * 60.0
         + [seconds doubleValue];
}

static NSString *VEStampFromTime(double time)
{
  if (time < 0.0)
    time = 0.0;
  long long milliseconds = (long long) llround(time * 1000.0);
  return [NSString stringWithFormat: @"%02lld:%02lld:%02lld,%03lld",
                   milliseconds / 3600000,
                   (milliseconds / 60000) % 60,
                   (milliseconds / 1000) % 60,
                   milliseconds % 1000];
}

@implementation VESubtitleFile

+ (NSArray<VESubtitle *> *)subtitlesFromSRTString:(NSString *)text
{
  NSMutableArray<VESubtitle *> *subtitles = [NSMutableArray array];
  if ([text length] == 0)
    return subtitles;

  /* Written on every system, so both line endings turn up. */
  NSString *normalized =
    [[text stringByReplacingOccurrencesOfString: @"\r\n" withString: @"\n"]
      stringByReplacingOccurrencesOfString: @"\r" withString: @"\n"];

  for (NSString *block in [normalized componentsSeparatedByString: @"\n\n"])
    {
      NSMutableArray<NSString *> *lines = [NSMutableArray array];
      for (NSString *line in [block componentsSeparatedByString: @"\n"])
        if ([[line stringByTrimmingCharactersInSet:
               [NSCharacterSet whitespaceCharacterSet]] length] > 0)
          [lines addObject: line];
      if ([lines count] < 2)
        continue;

      /* The counter is optional; the times are the line with the arrow. */
      NSUInteger timeIndex = NSNotFound;
      for (NSUInteger i = 0; i < [lines count]; i++)
        if ([lines[i] rangeOfString: @"-->"].location != NSNotFound)
          {
            timeIndex = i;
            break;
          }
      if (timeIndex == NSNotFound || timeIndex + 1 >= [lines count])
        continue;

      NSArray<NSString *> *times =
        [lines[timeIndex] componentsSeparatedByString: @"-->"];
      if ([times count] != 2)
        continue;
      double start = VETimeFromStamp(times[0]);
      double end = VETimeFromStamp(times[1]);
      if (start < 0.0 || end < start)
        continue;

      NSArray<NSString *> *body =
        [lines subarrayWithRange:
          NSMakeRange(timeIndex + 1, [lines count] - timeIndex - 1)];
      VESubtitle *subtitle =
        [VESubtitle subtitleWithStart: start
                                  end: end
                                 text: [body componentsJoinedByString: @"\n"]];
      [subtitles addObject: subtitle];
      [subtitle release];
    }
  return subtitles;
}

+ (NSString *)srtStringFromSubtitles:(NSArray<VESubtitle *> *)subtitles
{
  NSMutableString *text = [NSMutableString string];
  NSUInteger number = 1;
  for (VESubtitle *subtitle in subtitles)
    {
      [text appendFormat: @"%lu\n", (unsigned long) number++];
      [text appendFormat: @"%@ --> %@\n",
                          VEStampFromTime(subtitle.startTime),
                          VEStampFromTime(subtitle.endTime)];
      [text appendFormat: @"%@\n\n", subtitle.text ?: @""];
    }
  return text;
}

+ (NSArray<VESubtitle *> *)subtitlesFromURL:(NSURL *)url
                                       error:(NSError **)error
{
  NSString *text = [NSString stringWithContentsOfURL: url
                                            encoding: NSUTF8StringEncoding
                                               error: error];
  if (text == nil)
    return nil;
  return [self subtitlesFromSRTString: text];
}

+ (BOOL)writeSubtitles:(NSArray<VESubtitle *> *)subtitles
                 toURL:(NSURL *)url
                 error:(NSError **)error
{
  return [[self srtStringFromSubtitles: subtitles]
           writeToURL: url
           atomically: YES
             encoding: NSUTF8StringEncoding
                error: error];
}

@end
