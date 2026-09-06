/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VEProject missing-asset detection and relinking
 * (SPEC 31). Headless, Foundation only. */

#import <Foundation/Foundation.h>
#import <unistd.h>
#import "Testing.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEMediaAsset.h"

static NSString *tempDir(void)
{
  static NSString *path;
  if (path == nil)
    path = [[NSTemporaryDirectory()
              stringByAppendingFormat: @"ve-relink-test-%d", (int)getpid()] retain];
  [[NSFileManager defaultManager] createDirectoryAtPath: path
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: nil];
  return path;
}

static VEMediaAsset *assetWithPath(NSString *relativePath)
{
  VEMediaAsset *a = [VEMediaAsset new];
  a.uniqueID = [[NSUUID UUID] UUIDString];
  a.name = [relativePath lastPathComponent];
  a.fileURL = [NSURL fileURLWithPath:
                 [tempDir() stringByAppendingPathComponent: relativePath]];
  a.mediaType = VEMediaTypeVideo;
  return a;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  /* --- hasMissingAssets and missingAssets on clean project --- */
  {
    VEProject *p = [VEProject new];
    VEMediaAsset *a = assetWithPath(@"clip.mp4");
    [p addAsset: a];

    PASS(p.hasMissingAssets == YES, "project detects missing asset");
    PASS([p.missingAssets count] == 1, "missingAssets returns the missing asset");
    PASS(p.missingAssets[0] == a, "missingAssets returns correct asset");
  }

  /* --- hasMissingAssets returns NO when all assets exist --- */
  {
    VEProject *p = [VEProject new];
    NSString *path = [tempDir() stringByAppendingPathComponent: @"exists.mp4"];
    [[NSData data] writeToFile: path atomically: YES];

    VEMediaAsset *a = assetWithPath(@"exists.mp4");
    [p addAsset: a];

    PASS(p.hasMissingAssets == NO, "no missing assets when file exists");
    PASS([p.missingAssets count] == 0, "missingAssets is empty when file exists");
  }

  /* --- relinkAsset:withURL: updates the asset URL --- */
  {
    VEProject *p = [VEProject new];
    NSString *oldPath = [tempDir() stringByAppendingPathComponent: @"old.mp4"];
    NSString *newPath = [tempDir() stringByAppendingPathComponent: @"new.mp4"];
    [[NSData data] writeToFile: newPath atomically: YES];

    VEMediaAsset *a = assetWithPath(@"old.mp4");
    [p addAsset: a];

    NSURL *newURL = [NSURL fileURLWithPath: newPath];
    BOOL result = [p relinkAsset: a withURL: newURL];

    PASS(result == YES, "relinkAsset: returns YES on success");
    PASS([a.fileURL isEqual: newURL], "asset URL updated after relink");
    PASS(p.hasMissingAssets == NO, "project has no missing assets after relink");
  }

  /* --- relinkAsset:withURL: fails for nil inputs --- */
  {
    VEProject *p = [VEProject new];
    VEMediaAsset *a = assetWithPath(@"missing.mp4");
    [p addAsset: a];

    PASS([p relinkAsset: nil withURL: [NSURL fileURLWithPath: @"/tmp/x"]] == NO,
         "relinkAsset: returns NO for nil asset");
    PASS([p relinkAsset: a withURL: nil] == NO,
         "relinkAsset: returns NO for nil URL");
  }

  /* --- relinkAsset:withURL: fails when new URL does not exist --- */
  {
    VEProject *p = [VEProject new];
    VEMediaAsset *a = assetWithPath(@"missing.mp4");
    [p addAsset: a];

    NSURL *fakeURL = [NSURL fileURLWithPath: @"/nonexistent/fake.mp4"];
    PASS([p relinkAsset: a withURL: fakeURL] == NO,
         "relinkAsset: returns NO when new URL does not exist");
  }

  /* --- fileExists on VEMediaAsset --- */
  {
    VEMediaAsset *a = [VEMediaAsset new];
    a.fileURL = nil;
    PASS(a.fileExists == NO, "fileExists returns NO for nil URL");

    NSString *path = [tempDir() stringByAppendingPathComponent: @"testfile.txt"];
    [[NSData data] writeToFile: path atomically: YES];
    a.fileURL = [NSURL fileURLWithPath: path];
    PASS(a.fileExists == YES, "fileExists returns YES when file exists");

    a.fileURL = [NSURL fileURLWithPath: @"/nonexistent/file.txt"];
    PASS(a.fileExists == NO, "fileExists returns NO for nonexistent file");

    a.fileURL = [NSURL URLWithString: @"http://example.com/file.txt"];
    PASS(a.fileExists == NO, "fileExists returns NO for non-file URL");
  }

  /* cleanup */
  NSString *dir = tempDir();
  [fm removeItemAtPath: dir error: nil];

  [arp release];
  return 0;
}
