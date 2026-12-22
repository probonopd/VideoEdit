/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "VEMediaAsset.h"
#import "VEProxyManager.h"
#import "VEWaveformStore.h"
#import "VETestFixtures.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  [VEWaveformStore setCacheBaseDirectory:
        [WEFixtureDir() stringByAppendingPathComponent: @"Cache"]];

  VEProxyManager *manager = [VEProxyManager sharedManager];
  PASS(manager != nil, "%s", "VEProxyManager singleton exists");

  NSString *cacheDir = manager.proxyCacheDirectory;
  PASS(cacheDir != nil && cacheDir.length > 0,
       "%s (%s)", "proxy cache directory is non-empty",
       cacheDir.UTF8String);

  VEMediaAsset *asset = [VEMediaAsset new];
  asset.fileURL = [NSURL fileURLWithPath: WEVideoWithSine()];
  asset.uniqueID = [[NSUUID UUID] UUIDString];

  PASS(![manager hasProxyForAsset: asset],
       "%s", "no proxy exists initially");

  NSString *proxyPath = [manager proxyPathForAsset: asset];
  PASS(proxyPath == nil, "%s", "proxy path is nil when no proxy exists");

  __block BOOL generationCompleted = NO;
  __block BOOL generationSucceeded = NO;
  __block NSError *generationError = nil;

  [manager generateProxyForAsset: asset
                      completion: ^(BOOL success, NSError *error) {
                        generationCompleted = YES;
                        generationSucceeded = success;
                        generationError = error;
                      }];

  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 60.0];
  while (!generationCompleted && [[NSDate date] compare: deadline] == NSOrderedAscending)
    {
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    }

  PASS(generationCompleted, "%s", "proxy generation completed");
  PASS(generationSucceeded, "%s", "proxy generation succeeded");

  if (generationError != nil)
    NSLog(@"DEBUG: generation error: %@", generationError.localizedDescription);

  NSString *newProxyPath = [manager proxyPathForAsset: asset];
  PASS(newProxyPath != nil,
       "%s (%s)", "proxy path exists after generation",
       newProxyPath ? newProxyPath.UTF8String : "nil");

  if (newProxyPath != nil)
    {
      BOOL fileExists = [[NSFileManager defaultManager] fileExistsAtPath: newProxyPath];
      PASS(fileExists, "%s", "proxy file actually exists on disk");
    }

  PASS([manager hasProxyForAsset: asset],
       "%s", "hasProxyForAsset returns YES after generation");

  [manager removeProxyForAsset: asset];
  PASS(![manager hasProxyForAsset: asset],
       "%s", "no proxy after removal");

  VEMediaAsset *nilAsset = nil;
  PASS([manager proxyPathForAsset: nilAsset] == nil,
       "%s", "proxyPathForAsset handles nil asset");

  [manager removeProxyForAsset: nilAsset];

  VEMediaAsset *asset2 = [VEMediaAsset new];
  asset2.uniqueID = [[NSUUID UUID] UUIDString];
  [manager cancelGenerationForAsset: asset2];

  PASS(YES, "%s", "cancelGenerationForAsset handles unknown asset gracefully");

  [manager removeAllProxies];

  VEMediaAsset *videoAsset = [VEMediaAsset new];
  videoAsset.uniqueID = [[NSUUID UUID] UUIDString];
  videoAsset.fileURL = [NSURL fileURLWithPath: WEVideoWithSine()];
  videoAsset.mediaType = VEMediaTypeVideo;

  __block BOOL gen2Completed = NO;
  [manager generateProxyForAsset: videoAsset
                      completion: ^(BOOL success, NSError *error) {
                        gen2Completed = YES;
                      }];

  deadline = [NSDate dateWithTimeIntervalSinceNow: 60.0];
  while (!gen2Completed && [[NSDate date] compare: deadline] == NSOrderedAscending)
    {
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    }

  PASS([manager hasProxyForAsset: videoAsset],
       "%s", "second video asset gets proxy generated");

  WECleanupFixtures();
  [arp release];
  return 0;
}
