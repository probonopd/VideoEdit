/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEExportFinisher.h"
#import "VEToolLocator.h"
#import "NSTask+VELaunch.h"

#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

NSString * const VEExportFinisherErrorDomain = @"VEExportFinisherErrorDomain";

/* An encoder that ran out of room leaves less than this; a disk with more
 * than this free was not the reason. */
static const long long kDiskFullBytes = 2 * 1024 * 1024;

static NSError *FinisherError(VEExportFinisherError code, NSString *message,
                              NSString *detail)
{
  NSMutableDictionary *info =
    [NSMutableDictionary dictionaryWithObject: message
                                       forKey: NSLocalizedDescriptionKey];
  if ([detail length] > 0)
    info[NSLocalizedRecoverySuggestionErrorKey] = detail;
  return [NSError errorWithDomain: VEExportFinisherErrorDomain
                             code: code
                         userInfo: info];
}

@implementation VEExportFinisher

+ (NSString *)workingPathForPath:(NSString *)path
{
  NSString *name = [NSString stringWithFormat: @".export-%@.part",
                             [[NSUUID UUID] UUIDString]];
  return [[path stringByDeletingLastPathComponent]
           stringByAppendingPathComponent: name];
}

+ (long long)freeBytesForPath:(NSString *)path
{
  NSDictionary *attributes = [[NSFileManager defaultManager]
    attributesOfFileSystemForPath: [path stringByDeletingLastPathComponent]
                            error: NULL];
  NSNumber *free = attributes[NSFileSystemFreeSize];
  return free != nil ? [free longLongValue] : -1;
}

+ (NSError *)diskFullErrorForPath:(NSString *)path
{
  long long free = [self freeBytesForPath: path];
  if (free < 0 || free > kDiskFullBytes)
    return nil;
  return FinisherError(VEExportFinisherErrorDiskFull,
                       _(@"There is no room left on the disk."), nil);
}

/* Runs a tool to its end; its output, or nil when it failed, and then what
 * it said in *complaint. */
+ (NSData *)outputOfTool:(NSString *)name
               arguments:(NSArray<NSString *> *)arguments
               complaint:(NSString **)complaint
{
  NSString *path = [VEToolLocator pathOfExecutable: name];
  if (path == nil)
    {
      *complaint = [NSString stringWithFormat: _(@"%@ was not found."), name];
      return nil;
    }
  NSTask *task = [[NSTask new] autorelease];
  NSPipe *output = [NSPipe pipe];
  task.launchPath = path;
  task.arguments = arguments;
  task.standardInput = [NSFileHandle fileHandleWithNullDevice];
  /* One pipe for both, so that neither can fill up unread. */
  task.standardOutput = output;
  task.standardError = output;
  [task launchRegistered];
  NSData *data = [[output fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  if ([task terminationStatus] == 0)
    return data;
  *complaint = [[[NSString alloc] initWithData: data
                                      encoding: NSUTF8StringEncoding]
                 autorelease];
  return nil;
}

/* Seconds of film in the file, or -1 when it is no readable film. */
+ (double)secondsOfFile:(NSString *)path complaint:(NSString **)complaint
{
  NSData *output =
    [self outputOfTool: @"ffprobe"
             arguments: @[ @"-v", @"error", @"-show_entries",
                           @"format=duration", @"-of", @"csv=p=0", path ]
             complaint: complaint];
  if (output == nil)
    return -1.0;
  NSString *text =
    [[[NSString alloc] initWithData: output
                           encoding: NSUTF8StringEncoding] autorelease];
  double seconds = 0.0;
  if (![[NSScanner scannerWithString: text] scanDouble: &seconds])
    {
      *complaint = text;
      return -1.0;
    }
  return seconds;
}

+ (NSString *)escapedMetadata:(NSString *)text
{
  NSMutableString *escaped = [NSMutableString string];
  for (NSUInteger i = 0; i < [text length]; i++)
    {
      unichar c = [text characterAtIndex: i];
      if (c == '=' || c == ';' || c == '#' || c == '\\' || c == '\n')
        [escaped appendString: @"\\"];
      [escaped appendFormat: @"%C", c];
    }
  return escaped;
}

+ (NSString *)chapterMetadataForMarkers:(NSArray<NSDictionary *> *)markers
                               duration:(double)seconds
{
  NSArray<NSDictionary *> *sorted = [markers sortedArrayUsingDescriptors:
    @[ [NSSortDescriptor sortDescriptorWithKey: @"time" ascending: YES] ]];
  NSMutableString *text = [NSMutableString stringWithString: @";FFMETADATA1\n"];
  /* Players begin the first chapter with the film; one that is meant to
   * begin later would take all others along to an earlier time. */
  if ([sorted count] > 0 && [sorted[0][@"time"] doubleValue] >= 0.001)
    sorted = [@[ @{ @"time": @0.0, @"label": _(@"Beginning") } ]
               arrayByAddingObjectsFromArray: sorted];
  for (NSUInteger i = 0; i < [sorted count]; i++)
    {
      double start = [sorted[i][@"time"] doubleValue];
      double end = i + 1 < [sorted count]
        ? [sorted[i + 1][@"time"] doubleValue] : seconds;
      if (end <= start)
        continue;
      [text appendFormat: @"[CHAPTER]\nTIMEBASE=1/1000\nSTART=%lld\n"
                          @"END=%lld\ntitle=%@\n",
                          llround(start * 1000.0), llround(end * 1000.0),
                          [self escapedMetadata: sorted[i][@"label"]]];
    }
  return text;
}

/* A copy of the film with chapters, or nil. The streams are copied, not
 * encoded again. */
+ (NSString *)fileWithChapters:(NSArray<NSDictionary *> *)chapters
                        ofFile:(NSString *)workingPath
                       seconds:(double)seconds
                     container:(NSString *)container
                     complaint:(NSString **)complaint
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *result = [self workingPathForPath: workingPath];
  NSString *list = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [[result lastPathComponent] stringByAppendingPathExtension: @"txt"]];
  NSError *writeError = nil;
  if (![[self chapterMetadataForMarkers: chapters duration: seconds]
         writeToFile: list atomically: YES encoding: NSUTF8StringEncoding
               error: &writeError])
    {
      *complaint = [writeError localizedDescription];
      return nil;
    }
  NSMutableArray<NSString *> *arguments = [NSMutableArray arrayWithArray:
    @[ @"-nostdin", @"-v", @"error", @"-y", @"-i", workingPath,
       @"-f", @"ffmetadata", @"-i", list, @"-map", @"0",
       @"-map_metadata", @"0", @"-map_chapters", @"1", @"-c", @"copy" ]];
  /* As the exporter does, for web pages. */
  if ([@[ @"mp4", @"mov" ] containsObject: container])
    [arguments addObjectsFromArray: @[ @"-movflags", @"+faststart" ]];
  [arguments addObjectsFromArray: @[ @"-f", container, result ]];
  NSData *output = [self outputOfTool: @"ffmpeg" arguments: arguments
                            complaint: complaint];
  [fm removeItemAtPath: list error: NULL];
  if (output != nil
      && [self secondsOfFile: result complaint: complaint] >= seconds - 1.0)
    return result;
  [fm removeItemAtPath: result error: NULL];
  return nil;
}

/* Taking the name with an empty file first tells safely, on every file
 * system, whether somebody else has it. */
static BOOL ClaimName(NSString *path)
{
  int fd = open([path fileSystemRepresentation], O_WRONLY | O_CREAT | O_EXCL,
                0600);
  if (fd < 0)
    return NO;
  close(fd);
  return YES;
}

+ (BOOL)moveWorkingFile:(NSString *)workingPath
                 toPath:(NSString *)path
               replaces:(BOOL)replaces
                  error:(NSError **)error
{
  BOOL mayMove = replaces || ClaimName(path);
  /* Replaces a film of the same name in one step. */
  if (mayMove && rename([workingPath fileSystemRepresentation],
                        [path fileSystemRepresentation]) == 0)
    return YES;
  NSString *reason = [NSString stringWithUTF8String: strerror(errno)];
  if (mayMove && !replaces)
    unlink([path fileSystemRepresentation]);
  [[NSFileManager defaultManager] removeItemAtPath: workingPath error: NULL];
  if (error != NULL)
    *error = FinisherError(VEExportFinisherErrorCannotMove,
      _(@"The film could not be saved under the chosen name."), reason);
  return NO;
}

+ (BOOL)finishWorkingFile:(NSString *)workingPath
                     path:(NSString *)path
          expectedSeconds:(double)expectedSeconds
                 chapters:(NSArray<NSDictionary *> *)chapters
                container:(NSString *)container
                  warning:(NSError **)warning
                    error:(NSError **)error
{
  return [self finishWorkingFile: workingPath path: path replaces: YES
                 expectedSeconds: expectedSeconds chapters: chapters
                       container: container warning: warning error: error];
}

+ (BOOL)finishWorkingFile:(NSString *)workingPath
                     path:(NSString *)path
                 replaces:(BOOL)replaces
          expectedSeconds:(double)expectedSeconds
                 chapters:(NSArray<NSDictionary *> *)chapters
                container:(NSString *)container
                  warning:(NSError **)warning
                    error:(NSError **)error
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *complaint = nil;
  double seconds = [self secondsOfFile: workingPath complaint: &complaint];
  /* Containers round to whole frames and sound packets. */
  double tolerance = MAX(1.0, expectedSeconds * 0.01);
  if (seconds < expectedSeconds - tolerance)
    {
      /* Asked before the unfinished film makes room again. */
      NSError *full = [self diskFullErrorForPath: workingPath];
      [fm removeItemAtPath: workingPath error: NULL];
      if (error != NULL)
        *error = full ?: FinisherError(VEExportFinisherErrorIncomplete,
          _(@"The export stopped before the end of the film."), complaint);
      return NO;
    }

  if ([chapters count] > 0)
    {
      NSString *withChapters = [self fileWithChapters: chapters
                                               ofFile: workingPath
                                              seconds: seconds
                                            container: container
                                            complaint: &complaint];
      if (withChapters != nil)
        {
          [fm removeItemAtPath: workingPath error: NULL];
          workingPath = withChapters;
        }
      else if (warning != NULL)
        *warning = FinisherError(VEExportFinisherErrorChapters,
          _(@"The film was exported, but without its chapters."), complaint);
    }

  return [self moveWorkingFile: workingPath toPath: path replaces: replaces
                         error: error];
}

@end
