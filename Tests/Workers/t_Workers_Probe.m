/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* VEProbeWorker contract: real files get every VEMediaAsset field filled
 * from ffprobe output, corrupt or missing files fail with a user-oriented
 * NSError in VEImportErrorDomain - never a guess. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "VEMediaAsset.h"
#import "VEProbeWorker.h"
#import "VETestFixtures.h"

static BOOL isPlistSafeValue(id value)
{
  if ([value isKindOfClass: [NSString class]]
      || [value isKindOfClass: [NSNumber class]])
    return YES;
  if ([value isKindOfClass: [NSDictionary class]])
    {
      for (id v in (NSDictionary *) value)
        if (!isPlistSafeValue(v))
          return NO;
      return YES;
    }
  if ([value isKindOfClass: [NSArray class]])
    {
      for (id v in (NSArray *) value)
        if (!isPlistSafeValue(v))
          return NO;
      return YES;
    }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  VEProbeWorker *probe = [VEProbeWorker new];

  /* --- video with sine audio: full field set --- */
  {
    VEMediaAsset *asset = [VEMediaAsset new];
    asset.fileURL = [NSURL fileURLWithPath: WEVideoWithSine()];
    NSError *error = nil;
    PASS([probe probeAsset: asset error: &error],
         "%s", "probe of video with sine audio succeeds");

    PASS(asset.uniqueID.length > 0, "%s", "uniqueID was assigned");
    PASS([asset.name isEqualToString: @"sine-video.mp4"],
         "%s (%s)", "name is the last path component",
         asset.name.UTF8String);
    PASS(asset.mediaType == VEMediaTypeVideo,
         "%s (%ld)", "classified as video", (long) asset.mediaType);
    PASS(asset.durationSeconds > 2.5 && asset.durationSeconds < 3.5,
         "%s (%.3f)", "duration about three seconds",
         asset.durationSeconds);
    PASS(asset.width == 320 && asset.height == 240,
         "%s (%dx%d)", "dimensions 320x240", asset.width, asset.height);
    PASS(asset.framesPerSecond > 24.0 && asset.framesPerSecond < 26.0,
         "%s (%.3f)", "frame rate about 25 fps",
         asset.framesPerSecond);
    PASS(asset.hasAudio == YES, "%s", "audio track detected");
    PASS(asset.audioSampleRate == 44100, "%s (%d)",
         "sample rate 44100", asset.audioSampleRate);
    PASS(asset.audioChannels >= 1, "%s (%d)",
         "channel count reported", asset.audioChannels);
    PASS(asset.fileSizeBytes > 0, "%s", "file size reported");
    PASS(asset.creationDate != nil, "%s", "creation date from file attrs");
    PASS(asset.metadata != nil && asset.metadata.count > 0,
         "%s", "metadata dictionary present");
    PASS([asset.metadata objectForKey: @"container_name"] != nil,
         "%s", "container_name in metadata");
    PASS(isPlistSafeValue(asset.metadata),
         "%s", "metadata is plist-safe");
  }

  /* --- silent video: audio-bearing even though quiet --- */
  {
    VEMediaAsset *asset = [VEMediaAsset new];
    asset.fileURL = [NSURL fileURLWithPath: WESilentVideo()];
    PASS([probe probeAsset: asset error: NULL],
         "%s", "probe of silent video succeeds");
    PASS(asset.mediaType == VEMediaTypeVideo,
         "%s", "silent video still classified as video");
    PASS(asset.hasAudio == YES,
         "%s", "silent audio track still counts as audio-bearing");
    PASS(asset.durationSeconds > 1.7 && asset.durationSeconds < 2.3,
         "%s (%.3f)", "silent video duration about two seconds",
         asset.durationSeconds);
  }

  /* --- plain wav: audio type --- */
  {
    VEMediaAsset *asset = [VEMediaAsset new];
    asset.fileURL = [NSURL fileURLWithPath: WESineWAV()];
    PASS([probe probeAsset: asset error: NULL],
         "%s", "probe of sine wav succeeds");
    PASS(asset.mediaType == VEMediaTypeAudio,
         "%s (%ld)", "wav classified as audio", (long) asset.mediaType);
    PASS(asset.durationSeconds > 1.7 && asset.durationSeconds < 2.3,
         "%s (%.3f)", "wav duration about two seconds",
         asset.durationSeconds);
    PASS(asset.width == 0 && asset.height == 0,
         "%s", "audio carries no dimensions");
    PASS(asset.hasAudio == YES && asset.audioSampleRate > 0,
         "%s (%d)", "audio stream fields filled",
         asset.audioSampleRate);
  }

  /* --- png: image type, zero duration by model convention --- */
  {
    VEMediaAsset *asset = [VEMediaAsset new];
    asset.fileURL = [NSURL fileURLWithPath: WEPNG()];
    PASS([probe probeAsset: asset error: NULL],
         "%s", "probe of png succeeds");
    PASS(asset.mediaType == VEMediaTypeImage,
         "%s (%ld)", "png classified as image", (long) asset.mediaType);
    PASS(asset.durationSeconds == 0.0,
         "%s", "image carries zero duration");
    PASS(asset.width == 64 && asset.height == 64,
         "%s (%dx%d)", "image dimensions 64x64",
         asset.width, asset.height);
    PASS(asset.hasAudio == NO, "%s", "image has no audio");
  }

  /* --- corrupt file: hard failure with user-oriented error --- */
  {
    VEMediaAsset *asset = [VEMediaAsset new];
    asset.fileURL = [NSURL fileURLWithPath: WECorruptMP4()];
    NSError *error = nil;
    BOOL ok = [probe probeAsset: asset error: &error];
    PASS(ok == NO, "%s", "corrupt file fails the probe");
    PASS(error != nil, "%s", "corrupt file yields an NSError");
    PASS(error != nil
         && [error.domain isEqual: VEImportErrorDomain],
         "%s (got %s)", "error domain is VEImportErrorDomain",
         error ? error.domain.UTF8String : "(nil)");
    PASS(error != nil
         && (error.code == VEImportErrorUnsupportedFile
             || error.code == VEImportErrorProbeFailed),
         "%s (%ld)", "code is UnsupportedFile or ProbeFailed",
         error ? (long) error.code : -1L);
    PASS(error != nil && error.localizedDescription.length > 0,
         "%s", "user-oriented message present");
    PASS(error != nil
         && [error.localizedDescription rangeOfString: @"could not"
                                              options:
                   NSCaseInsensitiveSearch].location != NSNotFound,
         "%s (%s)", "message phrased for users, not tools",
         error ? error.localizedDescription.UTF8String : "(nil)");
  }

  /* --- missing file: fails cleanly too --- */
  {
    VEMediaAsset *asset = [VEMediaAsset new];
    asset.fileURL =
      [NSURL fileURLWithPath:
                   @"/tmp/opencode/definitely-missing-file.mp4"];
    NSError *error = nil;
    PASS([probe probeAsset: asset error: &error] == NO,
         "%s", "missing file fails the probe");
    PASS(error != nil
         && [error.domain isEqual: VEImportErrorDomain],
         "%s", "missing file error in VEImportErrorDomain");
  }

  WECleanupFixtures();
  [arp release];
  return 0;
}
