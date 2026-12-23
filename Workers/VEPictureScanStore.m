/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEPictureScanStore.h"
#import "VEWaveformStore.h"

#include <sys/stat.h>
#include <utime.h>

static const double kDaysToKeep = 30.0;

@implementation VEPictureScanStore

+ (NSString *)nameForFile:(NSString *)path question:(NSString *)question
{
  struct stat info;
  if (path == nil || stat([path fileSystemRepresentation], &info) != 0)
    return nil;
  NSString *source = [NSString stringWithFormat: @"%@|%lld|%lld.%09ld|%@",
    path, (long long)info.st_size, (long long)info.st_mtime,
    (long)info.st_mtim.tv_nsec, question];
  /* FNV-1a: the hash of a string may differ from one run to the next. */
  unsigned long long hash = 14695981039346656037ULL;
  for (const char *c = [source UTF8String]; *c != '\0'; c++)
    hash = (hash ^ (unsigned char)*c) * 1099511628211ULL;
  return [NSString stringWithFormat: @"%016llx.plist", hash];
}

+ (NSString *)pathOfAnswerNamed:(NSString *)name
{
  return [[VEWaveformStore cacheDirectoryForKind: @"Scans"]
           stringByAppendingPathComponent: name];
}

+ (NSDictionary *)answerNamed:(NSString *)name
{
  if (name == nil)
    return nil;
  NSString *path = [self pathOfAnswerNamed: name];
  NSDictionary *answer = [NSDictionary dictionaryWithContentsOfFile: path];
  if (answer != nil)
    utime([path fileSystemRepresentation], NULL);
  return answer;
}

+ (void)keepAnswer:(NSDictionary *)answer named:(NSString *)name
{
  NSString *path = [self pathOfAnswerNamed: name];
  NSData *data = [NSPropertyListSerialization
    dataWithPropertyList: answer format: NSPropertyListXMLFormat_v1_0
                 options: 0 error: NULL];
  /* Written atomically: two scans of one file may end at once. */
  [data writeToFile: path atomically: YES];

  NSFileManager *files = [NSFileManager defaultManager];
  NSString *folder = [path stringByDeletingLastPathComponent];
  NSDate *oldest = [NSDate dateWithTimeIntervalSinceNow:
                             -kDaysToKeep * 86400.0];
  for (NSString *other in [files contentsOfDirectoryAtPath: folder
                                                     error: NULL])
    {
      NSString *old = [folder stringByAppendingPathComponent: other];
      NSDate *used = [[files attributesOfItemAtPath: old error: NULL]
                       fileModificationDate];
      if (used != nil && [used compare: oldest] == NSOrderedAscending)
        [files removeItemAtPath: old error: NULL];
    }
}

@end
