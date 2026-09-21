/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VERecentProjectsController.h"

NSString * const VERecentProjectsDidChangeNotification = @"VERecentProjectsDidChangeNotification";

static NSString *kRecentProjectsKey = @"VERecentProjectURLs";

@implementation VERecentProjectsController

+ (instancetype)sharedController
{
  static VERecentProjectsController *shared = nil;
  if (shared == nil)
    {
      shared = [[VERecentProjectsController alloc] init];
    }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _maxRecentCount = 10;
    }
  return self;
}

/* The defaults hold plain paths: an NSURL is not a property list object,
 * and writing one raises. */
- (NSArray<NSURL *> *)recentProjectURLs
{
  NSArray *paths = [[NSUserDefaults standardUserDefaults]
                     arrayForKey: kRecentProjectsKey];
  NSMutableArray<NSURL *> *result = [NSMutableArray array];
  for (id item in paths)
    {
      if ([item isKindOfClass: [NSString class]])
        [result addObject: [NSURL fileURLWithPath: item]];
    }
  return result;
}

- (void)saveRecentURLs:(NSArray<NSURL *> *)urls
{
  NSMutableArray<NSString *> *paths =
    [NSMutableArray arrayWithCapacity: [urls count]];
  for (NSURL *url in urls)
    {
      NSString *path = [url path];
      if (path != nil)
        [paths addObject: path];
    }
  [[NSUserDefaults standardUserDefaults] setObject: paths
                                            forKey: kRecentProjectsKey];
  [[NSUserDefaults standardUserDefaults] synchronize];
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VERecentProjectsDidChangeNotification
    object: self];
}

- (void)addRecentProjectURL:(NSURL *)url
{
  if (url == nil)
    return;

  NSMutableArray<NSURL *> *urls = [[self recentProjectURLs] mutableCopy];
  [urls removeObject: url];
  [urls insertObject: url atIndex: 0];

  if ([urls count] > _maxRecentCount)
    [urls removeObjectsInRange: NSMakeRange(_maxRecentCount, [urls count] - _maxRecentCount)];

  [self saveRecentURLs: urls];
}

- (void)removeRecentProjectURL:(NSURL *)url
{
  if (url == nil)
    return;

  NSMutableArray<NSURL *> *urls = [[self recentProjectURLs] mutableCopy];
  [urls removeObject: url];
  [self saveRecentURLs: urls];
}

- (void)clearRecentProjects
{
  [self saveRecentURLs: @[]];
}

- (void)updateOpenRecentMenu:(NSMenu *)menu target:(id)target action:(SEL)action
{
  NSArray<NSURL *> *urls = [self recentProjectURLs];
  NSInteger existingCount = [menu numberOfItems];

  while (existingCount > 0)
    {
      [menu removeItemAtIndex: existingCount - 1];
      existingCount--;
    }

  if ([urls count] == 0)
    {
      NSMenuItem *emptyItem = (NSMenuItem *)[menu addItemWithTitle: _(@"No Recent Projects")
                                              action: NULL
                                       keyEquivalent: @""];
      [emptyItem setEnabled: NO];
    }
  else
    {
      for (NSURL *url in urls)
        {
          NSString *filename = [[url path] lastPathComponent];
          NSString *path = [[url path] stringByDeletingLastPathComponent];
          NSString *title = [NSString stringWithFormat: @"%@  -  %@", filename, path];

      NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle: title
                                              action: action
                                       keyEquivalent: @""];
          [item setTarget: target];
          [item setRepresentedObject: url];
        }
    }

  [menu addItem: [NSMenuItem separatorItem]];
  NSMenuItem *clearItem = (NSMenuItem *)[menu addItemWithTitle: _(@"Clear Recent Items")
                                           action: @selector(clearRecentProjects:)
                                    keyEquivalent: @""];
  [clearItem setTarget: target];
}

@end
