/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* VEWaveformStore contract: peaks land in the Waveforms cache at 100
 * values per second, stay within 0..1, a silent file yields near-zero
 * peaks and a second access reuses the cache without regenerating. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "VEMediaAsset.h"
#import "VEProbeWorker.h"
#import "VEWaveformStore.h"
#import "VETestFixtures.h"
#include "../VETestShell.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* Keep every cache write inside the fixture tree. */
  NSString *cacheBase =
    [WEFixtureDir() stringByAppendingPathComponent: @"Cache"];
  [VEWaveformStore setCacheBaseDirectory: cacheBase];

  /* --- peaks for an audio-bearing video --- */
  {
    VEMediaAsset *asset = [VEMediaAsset new];
    asset.fileURL = [NSURL fileURLWithPath: WEVideoWithSine()];
    VEProbeWorker *probe = [VEProbeWorker new];
    PASS([probe probeAsset: asset error: NULL], "%s", "video probed");
    PASS(asset.durationSeconds > 0, "%s", "duration known");

    VEWaveformStore *store = [VEWaveformStore new];
    NSError *error = nil;
    PASS([store generatePeaksForAsset: asset error: &error],
         "%s (%s)", "peaks generated",
         error ? error.localizedDescription.UTF8String : "-");

    double rate = 0.0;
    NSArray<NSNumber *> *peaks =
      [store peaksForAssetID: asset.uniqueID outPeaksPerSecond: &rate];
    PASS(peaks != nil && peaks.count > 0, "%s", "peaks returned");

    NSInteger expected = (NSInteger) ceil(asset.durationSeconds
                                          * kVEPeaksPerSecond);
    PASS(abs((int) peaks.count - (int) expected) <= kVEPeaksPerSecond / 10,
         "%s (%ld vs %ld)", "peak count matches duration times rate",
         (long) peaks.count, (long) expected);
    PASS(fabs(rate - (double) kVEPeaksPerSecond) < 0.001,
         "%s (%.1f)", "rate reported as 100 per second", rate);

    BOOL withinUnit = YES;
    for (NSNumber *p in peaks)
      if (p.doubleValue < 0.0 || p.doubleValue > 1.0)
        withinUnit = NO;
    PASS(withinUnit, "%s", "all peak values within 0..1");

    /* The lavfi sine fixture tops out around -18 dB, so audible peaks
     * sit near 0.13; anything above silence proves real audio analysis. */
    double maxValue = 0.0;
    for (NSNumber *p in peaks)
      if (p.doubleValue > maxValue)
        maxValue = p.doubleValue;
    PASS(maxValue > 0.08 && maxValue < 0.30,
         "%s (%.3f)", "sine audio produces audible peaks", maxValue);

    /* Cache reuse: the file must not be rewritten on the second access.
     * Sleep past filesystem mtime granularity first. */
    NSString *peakPath = [[cacheBase stringByAppendingPathComponent:
                                            @"Waveforms"]
        stringByAppendingPathComponent:
          [asset.uniqueID stringByAppendingPathExtension: @"vepeak"]];
    NSDate *firstMtime = [[[[NSFileManager defaultManager]
          attributesOfItemAtPath: peakPath error: nil]
        objectForKey: NSFileModificationDate] copy];
    PASS(firstMtime != nil, "%s", "cache file exists on disk");
    [NSThread sleepForTimeInterval: 1.1];
    NSArray<NSNumber *> *again =
      [store peaksForAssetID: asset.uniqueID outPeaksPerSecond: NULL];
    NSDate *secondMtime = [[[NSFileManager defaultManager]
          attributesOfItemAtPath: peakPath error: nil]
        objectForKey: NSFileModificationDate];
    PASS(again != nil && again.count == peaks.count,
         "%s", "second access returns the cached peaks");
    PASS(secondMtime != nil
         && [secondMtime isEqualToDate: firstMtime],
         "%s", "cache file was not regenerated");
  }

  /* --- silent wav: near-zero envelope --- */
  {
    VEMediaAsset *asset = [VEMediaAsset new];
    asset.fileURL = [NSURL fileURLWithPath: WESilenceWAV()];
    VEProbeWorker *probe = [VEProbeWorker new];
    PASS([probe probeAsset: asset error: NULL], "%s", "silence probed");
    PASS(asset.hasAudio, "%s", "silence still counts as audio-bearing");

    VEWaveformStore *store = [VEWaveformStore new];
    PASS([store generatePeaksForAsset: asset error: NULL],
         "%s", "silent peaks generated");
    NSArray<NSNumber *> *silentPeaks =
      [store peaksForAssetID: asset.uniqueID outPeaksPerSecond: NULL];
    PASS(silentPeaks != nil && silentPeaks.count > 0,
         "%s", "silent peaks returned");

    BOOL nearZero = YES;
    for (NSNumber *p in silentPeaks)
      if (p.doubleValue > 0.01)
        nearZero = NO;
    PASS(nearZero, "%s", "digital silence stays near zero");
  }

  /* --- longer than what is analyzed: a lecture, a whole concert --- */
  {
    NSString *path = [WEFixtureDir()
      stringByAppendingPathComponent: @"long.wav"];
    NSString *command = [NSString stringWithFormat:
      @"ffmpeg -nostdin -v error -y -f lavfi -i sine=r=8000:d=2400 '%@'",
      path];
    PASS(VETestShell([command UTF8String]) == 0, "forty minutes of sound made");
    VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
    asset.uniqueID = @"long";
    asset.fileURL = [NSURL fileURLWithPath: path];
    VEWaveformStore *store = [[VEWaveformStore new] autorelease];
    PASS([store generatePeaksForAsset: asset error: NULL],
         "its analysis comes to an end");
  }

  WECleanupFixtures();
  [arp release];
  return 0;
}
