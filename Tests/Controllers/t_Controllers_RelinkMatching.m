/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* When a whole folder of media moved, pointing at its new place must
 * bring back every file at once (SPEC 31): the files are matched by name,
 * anywhere below the folder, and nothing else is ever substituted. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VERelinkDialog.h"
#import "VEMediaAsset.h"

static NSString *TemporaryPath(NSString *name)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-relinkdir-%d-%@", (int)getpid(), name]];
}

static void writeFile(NSString *path)
{
  [[NSFileManager defaultManager]
    createDirectoryAtPath: [path stringByDeletingLastPathComponent]
    withIntermediateDirectories: YES attributes: nil error: NULL];
  [@"x" writeToFile: path atomically: YES
           encoding: NSUTF8StringEncoding error: NULL];
}

static VEMediaAsset *assetNamed(NSString *name)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = name;
  asset.fileURL = [NSURL fileURLWithPath:
    [@"/gone/for/good" stringByAppendingPathComponent: name]];
  return asset;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  NSString *folder = TemporaryPath(@"new-home");
  writeFile([folder stringByAppendingPathComponent: @"a.mp4"]);
  writeFile([folder stringByAppendingPathComponent: @"deeper/b.mp4"]);
  writeFile([folder stringByAppendingPathComponent: @"deeper/unrelated.mp4"]);

  VEMediaAsset *a = assetNamed(@"a.mp4");
  VEMediaAsset *b = assetNamed(@"b.mp4");
  VEMediaAsset *lost = assetNamed(@"nowhere.mp4");

  NSDictionary<NSString *, NSURL *> *matches =
    [VERelinkDialog matchesForAssets: @[ a, b, lost ]
                            inFolder: [NSURL fileURLWithPath: folder]];

  PASS([matches count] == 2, "the two files that are there are found (%lu)",
       (unsigned long)[matches count]);
  PASS([[matches[a.uniqueID] path] isEqualToString:
          [folder stringByAppendingPathComponent: @"a.mp4"]],
       "a file directly in the folder");
  PASS([[matches[b.uniqueID] path] isEqualToString:
          [folder stringByAppendingPathComponent: @"deeper/b.mp4"]],
       "and one further down in it");
  PASS(matches[lost.uniqueID] == nil,
       "a file that is not there is left missing rather than replaced");

  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [arp release];
  return 0;
}
