/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECaptureTools.h"
#import "VEToolLocator.h"
#import "NSTask+VELaunch.h"

@implementation VECaptureTools

/* Standard output, or with wantsErrors the messages; status gets the exit
 * code. */
+ (NSString *)run:(NSString *)tool
        arguments:(NSArray<NSString *> *)arguments
      wantsErrors:(BOOL)wantsErrors
           status:(int *)status
{
  NSString *path = [VEToolLocator pathOfExecutable: tool];
  if (path == nil)
    return nil;
  NSTask *task = [[NSTask new] autorelease];
  NSPipe *pipe = [NSPipe pipe];
  NSFileHandle *nowhere = [NSFileHandle fileHandleWithNullDevice];
  [task setLaunchPath: path];
  [task setArguments: arguments];
  [task setStandardInput: nowhere];
  [task setStandardOutput: wantsErrors ? (id)nowhere : (id)pipe];
  [task setStandardError: wantsErrors ? (id)pipe : (id)nowhere];
  [task launchRegistered];
  NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  if (status != NULL)
    *status = [task terminationStatus];
  return [[[NSString alloc] initWithData: data
                                encoding: NSUTF8StringEncoding] autorelease];
}

+ (NSString *)outputOfFFmpegWithArguments:(NSArray<NSString *> *)arguments
{
  return [self run: @"ffmpeg" arguments: arguments wantsErrors: NO
            status: NULL];
}

+ (NSSet<NSString *> *)inputDevices
{
  static NSSet *devices = nil;
  if (devices != nil)
    return devices;
  NSMutableSet *found = [NSMutableSet set];
  NSString *text = [self outputOfFFmpegWithArguments:
                           @[ @"-hide_banner", @"-devices" ]];
  for (NSString *line in [text componentsSeparatedByString: @"\n"])
    {
      /* " D  x11grab  X11 screen capture": D in the first column means that
       * FFmpeg can read from it; "a,b" lists aliases. */
      NSMutableArray *words = [NSMutableArray array];
      for (NSString *word in [line componentsSeparatedByCharactersInSet:
                               [NSCharacterSet whitespaceCharacterSet]])
        if ([word length] > 0)
          [words addObject: word];
      if ([line length] < 4 || [line characterAtIndex: 1] != 'D'
          || [words count] < 2)
        continue;
      [found addObjectsFromArray:
               [words[1] componentsSeparatedByString: @","]];
    }
  devices = [found copy];
  return devices;
}

+ (BOOL)runFFmpegWithArguments:(NSArray<NSString *> *)arguments
                        reason:(NSString **)reason
{
  int status = -1;
  NSString *said = [self run: @"ffmpeg"
                   arguments: [@[ @"-hide_banner", @"-loglevel", @"error",
                                  @"-nostdin", @"-y" ]
                                arrayByAddingObjectsFromArray: arguments]
                 wantsErrors: YES
                      status: &status];
  if (status != 0 && reason != NULL)
    *reason = [[[said stringByTrimmingCharactersInSet:
                        [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                 componentsSeparatedByString: @"\n"] lastObject]
              ?: _(@"FFmpeg was not found.");
  return status == 0;
}

+ (double)lengthOfFile:(NSString *)path
{
  NSString *header = [self run: @"ffprobe"
                     arguments: @[ @"-v", @"error",
                                   @"-show_entries", @"format=duration",
                                   @"-of", @"csv=p=0", path ]
                   wantsErrors: NO
                        status: NULL];
  if ([header doubleValue] > 0.0)
    return [header doubleValue];
  NSString *packets = [self run: @"ffprobe"
                      arguments: @[ @"-v", @"error",
                                    @"-select_streams", @"0",
                                    @"-show_entries",
                                    @"packet=pts_time,duration_time",
                                    @"-of", @"csv=p=0", path ]
                    wantsErrors: NO
                         status: NULL];
  double end = 0.0;
  for (NSString *line in [packets componentsSeparatedByString: @"\n"])
    {
      NSArray *fields = [line componentsSeparatedByString: @","];
      if ([fields count] >= 2)
        end = MAX(end, [fields[0] doubleValue] + [fields[1] doubleValue]);
    }
  return end;
}

@end
