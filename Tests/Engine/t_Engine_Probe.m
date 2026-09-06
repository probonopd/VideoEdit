/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* VEMLTProbe contract: real files report duration/fps/dimensions, missing
 * files fail cleanly with an error in VEMediaEngineErrorDomain. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTProbe.h"
#import "../../Model/VEMediaAsset.h"
#import "VETestFixtures.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- probe a real video file --- */
  {
    VEMediaAsset *asset = [VEMediaAsset new];
    NSError *error = nil;
    NSURL *url = [NSURL fileURLWithPath: VETestRedMP4()];
    PASS([VEMLTProbe probeFileAtURL: url intoAsset: asset error: &error],
         "%s", "probe of generated red.mp4 succeeds");

    double duration = asset.durationSeconds;
    PASS(duration > 1.7 && duration < 2.3,
         "%s (got %.3f)", "duration is about two seconds", duration);
    PASS(asset.framesPerSecond > 0.0,
         "%s (got %.3f)", "frames per second reported",
         asset.framesPerSecond);
    PASS(asset.width > 0 && asset.height > 0,
         "%s (%dx%d)", "dimensions reported", asset.width, asset.height);
    PASS(asset.mediaType == VEMediaTypeVideo,
         "%s", "type classified as video");
  }

  /* --- missing file path --- */
  {
    VEMediaAsset *asset = [VEMediaAsset new];
    NSError *error = nil;
    NSURL *url = [NSURL fileURLWithPath:
                             @"/tmp/opencode/definitely-missing-file.mp4"];
    BOOL ok = [VEMLTProbe probeFileAtURL: url intoAsset: asset
                                   error: &error];
    PASS(ok == NO, "%s", "missing file fails the probe");
    PASS(error != nil, "%s", "missing file yields an NSError");
    PASS(error != nil
         && [error.domain isEqual: VEMediaEngineErrorDomain],
         "%s (got domain %s)",
         "error lives in VEMediaEngineErrorDomain",
         error ? error.domain.UTF8String : "(nil)");
  }

  /* --- audio and still image classification --- */
  {
    VEMediaAsset *wav = [VEMediaAsset new];
    PASS([VEMLTProbe probeFileAtURL: [NSURL fileURLWithPath: VETestWAV()]
                          intoAsset: wav error: NULL],
         "%s", "probe of sine.wav succeeds");
    PASS(wav.mediaType == VEMediaTypeAudio,
         "%s", "wav classified as audio");
    PASS(wav.durationSeconds > 1.7 && wav.durationSeconds < 2.3,
         "%s (got %.3f)", "wav duration about two seconds",
         wav.durationSeconds);

    VEMediaAsset *png = [VEMediaAsset new];
    PASS([VEMLTProbe probeFileAtURL: [NSURL fileURLWithPath: VETestPNG()]
                          intoAsset: png error: NULL],
         "%s", "probe of img.png succeeds");
    PASS(png.mediaType == VEMediaTypeImage,
         "%s", "png classified as image");
    /* Images carry duration 0 by model convention; their display length
     * lives on the clip, not the asset (SPEC 21). */
    PASS(png.durationSeconds == 0.0,
         "%s (%.3f)", "image asset carries zero duration",
         png.durationSeconds);
  }

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
