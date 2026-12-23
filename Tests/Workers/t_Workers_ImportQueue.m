/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* VEImportQueue contract: a batch delivers every good asset plus one
 * error per bad file, all callbacks arrive on the main thread, files are
 * processed in FIFO order and the completion arrives exactly once. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "VEMediaAsset.h"
#import "VEImportQueue.h"
#import "VEWaveformStore.h"
#import "VETestFixtures.h"
#include <unistd.h>

static NSMutableArray *orderLog = nil;
static NSInteger completionCalls = 0;

int main(void)
{
  NSAutoreleasePool *outer = [NSAutoreleasePool new];
  orderLog = [NSMutableArray array];

  /* Keep every cache write inside the fixture tree. */
  NSString *cacheBase =
    [WEFixtureDir() stringByAppendingPathComponent: @"QueueCache"];
  [VEWaveformStore setCacheBaseDirectory: cacheBase];

  NSArray<NSURL *> *urls = @[
    [NSURL fileURLWithPath: WEVideoWithSine()],
    [NSURL fileURLWithPath: WECorruptMP4()],
    [NSURL fileURLWithPath: WESineWAV()],
    [NSURL fileURLWithPath: WEPNG()]
  ];

  __block NSArray<VEMediaAsset *> *deliveredAssets = nil;
  __block NSDictionary<NSURL *, NSError *> *deliveredErrors = nil;
  __block NSMutableArray *mainThreadChecks = [NSMutableArray array];

  VEImportQueue *queue = [VEImportQueue new];
  queue.progressHandler =
    ^(NSInteger completed, NSInteger total)
    {
      if ([NSThread isMainThread])
        [mainThreadChecks addObject: @"progress"];
      [orderLog addObject:
            [NSString stringWithFormat: @"progress %ld/%ld",
                (long) completed, (long) total]];
    };

  /* Run the batch and spin the runloop until the completion lands so
   * performSelectorOnMainThread deliveries actually happen. */
  [queue importFiles: urls
     completionHandler:
       ^(NSArray<VEMediaAsset *> *assets,
         NSDictionary<NSURL *, NSError *> *errors)
       {
         if ([NSThread isMainThread])
           [mainThreadChecks addObject: @"completion"];
         deliveredAssets = [assets retain];
         deliveredErrors = [errors retain];
         completionCalls++;
       }];

  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 120.0];
  while (!deliveredErrors && [deadline timeIntervalSinceNow] > 0.0)
    {
      NSAutoreleasePool *spin = [NSAutoreleasePool new];
      NSDate *tick = [NSDate dateWithTimeIntervalSinceNow: 0.05];
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                               beforeDate: tick];
      [spin release];
    }

  PASS(deliveredAssets != nil && deliveredErrors != nil,
       "%s", "completion arrived with both parts");
  PASS(completionCalls == 1, "%s (%ld)", "completion called exactly once",
       (long) completionCalls);

  PASS(deliveredAssets.count == 3,
       "%s (%lu)", "three good files produced three assets",
       (unsigned long) deliveredAssets.count);
  PASS(deliveredErrors.count == 1,
       "%s (%lu)", "the corrupt file produced exactly one error entry",
       (unsigned long) deliveredErrors.count);

  BOOL corruptReported =
    deliveredErrors[[NSURL fileURLWithPath: WECorruptMP4()]] != nil;
  PASS(corruptReported, "%s", "error keyed by the failing URL");

  /* Every delivered asset carries an ID and a name from its probe. */
  BOOL allIdentified = YES;
  for (VEMediaAsset *asset in deliveredAssets)
    if (asset.uniqueID.length == 0 || asset.name.length == 0)
      allIdentified = NO;
  PASS(allIdentified, "%s", "all assets identified by probe");

  /* FIFO: progress callbacks must be monotonically increasing. */
  int lastCompleted = 0;
  bool monotonic = true;
  for (NSString *entry in orderLog)
    {
      NSRange range = [entry rangeOfString: @"progress "];
      if (range.location == NSNotFound)
        continue;
      NSString *rest =
        [entry substringFromIndex: NSMaxRange(range)];
      NSArray *parts = [rest componentsSeparatedByString: @"/"];
      int completed = [parts.firstObject intValue];
      if (completed < lastCompleted)
        monotonic = false;
      lastCompleted = completed;
    }
  PASS(monotonic, "%s (%lu entries)", "FIFO order kept in progress log",
       (unsigned long) orderLog.count);

  PASS(mainThreadChecks.count >= 1,
       "%s (%lu checks)", "callbacks ran on the main thread",
       (unsigned long) mainThreadChecks.count);

  /* Give pending main-thread deliveries a moment to flush before the
   * process tears down. */
  deadline = [NSDate dateWithTimeIntervalSinceNow: 2.0];
  while ([deadline timeIntervalSinceNow] > 0.0)
    {
      NSAutoreleasePool *spin = [NSAutoreleasePool new];
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                               beforeDate:
          [NSDate dateWithTimeIntervalSinceNow: 0.05]];
      [spin release];
    }

  /* Empty batches complete immediately without spinning up threads. */
  __block BOOL emptyDone = NO;
  [queue importFiles: @[]
     completionHandler:
       ^(NSArray<VEMediaAsset *> *assets,
         NSDictionary<NSURL *, NSError *> *errors)
       {
         emptyDone = YES;
       }];
  PASS(emptyDone, "%s", "empty batch completes synchronously");

  /* The file types the import dialogs offer: one list for all of them,
   * and it has to cover what the editor can actually use, stills
   * included (SPEC 21). */
  {
    NSArray<NSString *> *types = [VEImportQueue importableFileTypes];
    PASS([types count] > 0, "there is a list of importable file types");
    for (NSString *extension in @[ @"mp4", @"mov", @"mkv", @"wav", @"mp3",
                                   @"png", @"jpg", @"tiff" ])
      PASS([types containsObject: extension],
           "%s can be imported", [extension UTF8String]);
  }

  /* Whole folders can be handed to the import: the media inside them is
   * found, anything else is left alone (SPEC 7). */
  {
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-folder-%d", (int)getpid()]];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath: [root stringByAppendingPathComponent: @"deeper"]
  withIntermediateDirectories: YES attributes: nil error: NULL];
    for (NSString *name in @[ @"a.mp4", @"notes.txt", @"deeper/b.wav",
                              @"deeper/c.png", @"deeper/readme.md" ])
      [@"x" writeToFile: [root stringByAppendingPathComponent: name]
             atomically: YES encoding: NSUTF8StringEncoding error: NULL];

    NSArray<NSURL *> *found = [VEImportQueue mediaFilesInURLs:
      @[ [NSURL fileURLWithPath: root] ]];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSURL *url in found)
      [names addObject: [[url path] lastPathComponent]];

    PASS([found count] == 3,
         "the media in a folder is found (%lu)", (unsigned long)[found count]);
    PASS([names containsObject: @"a.mp4"] && [names containsObject: @"b.wav"]
         && [names containsObject: @"c.png"],
         "film, sound and pictures, however deep they sit");
    PASS(![names containsObject: @"notes.txt"]
         && ![names containsObject: @"readme.md"],
         "and nothing that is not media");

    /* A file that was named directly is taken as it is. */
    NSURL *single = [NSURL fileURLWithPath:
      [root stringByAppendingPathComponent: @"a.mp4"]];
    NSArray<NSURL *> *one = [VEImportQueue mediaFilesInURLs: @[ single ]];
    PASS([one count] == 1 && [[one firstObject] isEqual: single],
         "a file that is named stays what it is");

    [fm removeItemAtPath: root error: NULL];
  }

  WECleanupFixtures();
  [outer release];
  return 0;
}
