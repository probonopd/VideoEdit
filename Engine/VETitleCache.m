/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETitleCache.h"
#import <AppKit/AppKit.h>
#import "VEClip.h"
#import "VEWaveformStore.h"

#include <unistd.h>
#include <utime.h>

static NSUInteger foundCount = 0;
static NSUInteger keptCount = 0;
static unsigned long long limit = 300ULL * 1024 * 1024;

@implementation VETitleCache

+ (NSString *)directory
{
  return [VEWaveformStore cacheDirectoryForKind: @"Titles"];
}

/* Fonts are asked on the main thread like everything of the toolkit. */
+ (void)noteFontInOrder:(NSMutableDictionary *)order
{
  if (![NSThread isMainThread])
    {
      [self performSelectorOnMainThread: _cmd withObject: order
                          waitUntilDone: YES];
      return;
    }
  if (NSApp == nil)
    [NSApplication sharedApplication];
  NSString *wanted = order[@"wanted"];
  NSFont *font = [wanted length] > 0
    ? [NSFont fontWithName: wanted size: 12.0] : nil;
  if (font == nil)
    font = [NSFont boldSystemFontOfSize: 12.0];
  order[@"font"] = [font fontName] ?: @"";
}

/* Changes with every build, and with it everything in the cache: whoever
 * changes how titles are drawn never sees a picture of before. */
+ (NSString *)build
{
  static NSString *build = nil;
  @synchronized (self)
    {
      if (build == nil)
        {
          NSDictionary *file = [[NSFileManager defaultManager]
            attributesOfItemAtPath: [[NSBundle mainBundle] executablePath]
                             error: NULL];
          build = [[NSString alloc] initWithFormat: @"%llu-%.0f",
            [file fileSize],
            [[file fileModificationDate] timeIntervalSince1970]];
        }
    }
  return build;
}

+ (NSString *)nameForTitleKey:(NSString *)titleKey
                      payload:(NSDictionary *)payload
                        width:(int)width
                       height:(int)height
                   pixelScale:(double)pixelScale
{
  NSMutableDictionary *order = [NSMutableDictionary dictionary];
  NSString *wanted = payload[VETitleFontNameKey];
  if ([wanted isKindOfClass: [NSString class]])
    order[@"wanted"] = wanted;
  [self noteFontInOrder: order];
  NSString *all = [NSString stringWithFormat: @"%@|%dx%d|%.6f|%@|%@",
    titleKey, width, height, pixelScale, order[@"font"], [self build]];
  return [[[[all dataUsingEncoding: NSUTF8StringEncoding] md5Digest]
            hexadecimalRepresentation]
           stringByAppendingPathExtension: @"png"];
}

/* A second name for the same file, or a second file where the two folders
 * are on different disks. */
static BOOL LinkOrCopy(NSString *from, NSString *to)
{
  if (link([from fileSystemRepresentation], [to fileSystemRepresentation])
      == 0)
    return YES;
  return [[NSFileManager defaultManager] copyItemAtPath: from toPath: to
                                                  error: NULL];
}

+ (BOOL)putPictureNamed:(NSString *)name atPath:(NSString *)path
{
  NSString *directory = [self directory];
  if (directory == nil)
    return NO;
  NSString *kept = [directory stringByAppendingPathComponent: name];
  NSFileManager *fm = [NSFileManager defaultManager];
  if ([[fm attributesOfItemAtPath: kept error: NULL] fileSize] < 8)
    return NO;
  [fm removeItemAtPath: path error: NULL];
  if (!LinkOrCopy(kept, path))
    return NO;
  /* Used now: the ones used longest ago go first. */
  utime([kept fileSystemRepresentation], NULL);
  __sync_fetch_and_add(&foundCount, 1);
  return YES;
}

+ (void)keepPictureAtPath:(NSString *)path named:(NSString *)name
{
  NSString *directory = [self directory];
  if (directory == nil)
    return;
  NSFileManager *fm = [NSFileManager defaultManager];
  /* Under its name only when it is whole. */
  NSString *arriving = [directory stringByAppendingPathComponent:
    [NSString stringWithFormat: @".%@.%d", name, (int)getpid()]];
  [fm removeItemAtPath: arriving error: NULL];
  if (!LinkOrCopy(path, arriving))
    return;
  if (rename([arriving fileSystemRepresentation],
             [[directory stringByAppendingPathComponent: name]
               fileSystemRepresentation]) != 0)
    {
      [fm removeItemAtPath: arriving error: NULL];
      return;
    }
  NSUInteger kept = __sync_add_and_fetch(&keptCount, 1);
  /* Looking at every file costs; now and then keeps the limit as well. */
  if (kept % 32 == 1)
    [self removeOldPictures];
}

+ (void)removeOldPictures
{
  NSString *directory = [self directory];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableArray<NSArray *> *files = [NSMutableArray array];
  unsigned long long total = 0;
  for (NSString *name in [fm contentsOfDirectoryAtPath: directory
                                                 error: NULL])
    {
      NSString *path = [directory stringByAppendingPathComponent: name];
      NSDictionary *file = [fm attributesOfItemAtPath: path error: NULL];
      if (file == nil)
        continue;
      total += [file fileSize];
      [files addObject: @[ [file fileModificationDate] ?: [NSDate date],
                           path, @([file fileSize]) ]];
    }
  if (total <= limit)
    return;
  [files sortUsingComparator: ^NSComparisonResult(NSArray *a, NSArray *b) {
    return [a[0] compare: b[0]];
  }];
  for (NSArray *file in files)
    {
      if (total <= limit * 8 / 10)
        break;
      [fm removeItemAtPath: file[1] error: NULL];
      total -= [file[2] unsignedLongLongValue];
    }
}

+ (NSUInteger)foundCount
{
  return __sync_fetch_and_add(&foundCount, 0);
}

+ (NSUInteger)keptCount
{
  return __sync_fetch_and_add(&keptCount, 0);
}

+ (void)setLimit:(unsigned long long)bytes
{
  limit = bytes;
}

@end
