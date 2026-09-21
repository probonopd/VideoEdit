/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMLTProbe.h"

#import "VEMediaEngine.h"
#import "VEMediaAsset.h"
#import "VEMLTRuntime.h"

#include <framework/mlt.h>
#include <stdlib.h>
#include <string.h>

/* Reads a stream frame-rate property like "meta.media.0.stream.frame_rate"
 * ("30000/1001" or plain number). */
static double VEProbeStreamFPS(mlt_properties props, int videoIndex)
{
  if (videoIndex < 0)
    return 0.0;
  char key[128];
  snprintf(key, sizeof(key), "meta.media.%d.stream.frame_rate", videoIndex);
  const char *raw = mlt_properties_get(props, key);
  if (!raw || !*raw)
    return 0.0;
  int num = 0, den = 1;
  if (sscanf(raw, "%d/%d", &num, &den) == 2 && num > 0 && den > 0)
    return (double)num / (double)den;
  double value = strtod(raw, NULL);
  return value > 0.0 ? value : 0.0;
}

static NSDictionary *VEProbePlistSafeMetadata(mlt_properties props)
{
  /* Only meta.attr.*.markup entries plus a few codec facts travel into the
   * project file; everything is coerced to strings so the plist stays
   * valid no matter what the demuxer reports. */
  NSMutableDictionary *meta = [NSMutableDictionary dictionary];
  int count = mlt_properties_count(props);
  for (int i = 0; i < count; i++)
    {
      const char *name = mlt_properties_get_name(props, i);
      if (!name)
        continue;
      const char *prefix = "meta.attr.";
      size_t prefixLen = strlen(prefix);
      if (strncmp(name, prefix, prefixLen) != 0)
        continue;
      const char *suffix = ".markup";
      size_t nameLen = strlen(name);
      size_t suffixLen = strlen(suffix);
      if (nameLen <= prefixLen + suffixLen ||
          strncmp(name + nameLen - suffixLen, suffix, suffixLen) != 0)
        continue;
      char key[256];
      size_t bodyLen = nameLen - prefixLen - suffixLen;
      if (bodyLen >= sizeof(key))
        bodyLen = sizeof(key) - 1;
      memcpy(key, name + prefixLen, bodyLen);
      key[bodyLen] = '\0';
      const char *value = mlt_properties_get_value(props, i);
      if (value && *value)
        meta[@(key)] = @(value);
    }
  const char *codec = mlt_properties_get(props, "meta.media.0.codec.name");
  if (codec && *codec)
    meta[@"codec"] = @(codec);
  const char *bitrate = mlt_properties_get(props, "meta.media.bit_rate");
  if (!bitrate || !*bitrate)
    bitrate = mlt_properties_get(props, "meta.media.0.codec.bit_rate");
  if (bitrate && *bitrate)
    meta[@"bit_rate"] = @(bitrate);
  return [meta copy];
}

@implementation VEMLTProbe

+ (BOOL)probeFileAtURL:(NSURL *)url
             intoAsset:(VEMediaAsset *)asset
                 error:(NSError **)error
{
  if (error)
    *error = nil;

  NSString *path = url.path;
  if (path.length == 0 || [[NSFileManager defaultManager] fileExistsAtPath:path] == NO)
    {
      if (error)
        {
          *error = [NSError errorWithDomain: VEMediaEngineErrorDomain
                                       code: VEMediaEngineErrorProbeFailed
                                   userInfo:
                      @{ NSLocalizedDescriptionKey:
                           _(@"The file could not be found."),
                         NSLocalizedFailureReasonErrorKey: path ?: @"" }];
        }
      return NO;
    }

  VEMLTEnsureRuntime();

  /* Fresh profile + producer per call so probes never touch shared MLT
   * state and can run on any worker thread (PLAN decision 8). */
  mlt_profile profile = mlt_profile_init(NULL);
  if (!profile)
    {
      if (error)
        *error = [NSError errorWithDomain: VEMediaEngineErrorDomain
                                     code: VEMediaEngineErrorServiceUnavailable
                                 userInfo:
                    @{ NSLocalizedDescriptionKey:
                         _(@"The media engine could not start.") }];
      return NO;
    }

  BOOL ok = NO;
  mlt_producer producer =
    mlt_factory_producer(profile, NULL, path.fileSystemRepresentation);
  double profileFPS = mlt_profile_fps(profile);

  if (!producer)
    {
      if (error)
        *error = [NSError errorWithDomain: VEMediaEngineErrorDomain
                                     code: VEMediaEngineErrorProbeFailed
                                 userInfo:
                    @{ NSLocalizedDescriptionKey:
                         _(@"The video could not be opened. The file may be "
                           @"damaged or in an unsupported format."),
                       NSLocalizedFailureReasonErrorKey: path }];
    }
  else
    {
      /* One forced frame pull makes lazy producers populate their full
       * property set (dimensions of images, stream metadata). */
      mlt_frame frame = NULL;
      if (mlt_service_get_frame((mlt_service)producer, &frame, 0) == 0 && frame)
        {
          uint8_t *buffer = NULL;
          mlt_image_format format = mlt_image_rgba;
          int width = 0, height = 0;
          mlt_frame_get_image(frame, &buffer, &format, &width, &height, 0);
          mlt_frame_close(frame);
        }

      mlt_properties props = mlt_producer_properties(producer);
      int audioIndex = mlt_properties_get_int(props, "audio_index");
      if (audioIndex == 0 && mlt_properties_get(props, "audio_index") == NULL)
        audioIndex = -1;
      int videoIndex = mlt_properties_get_int(props, "video_index");
      if (videoIndex == 0 && mlt_properties_get(props, "video_index") == NULL)
        videoIndex = -1;

      double fps = VEProbeStreamFPS(props, videoIndex);
      if (fps <= 0.0)
        fps = profileFPS > 0.0 ? profileFPS : 25.0;
      int lengthFrames = (int)mlt_producer_get_length(producer);
      double duration = profileFPS > 0.0 ? lengthFrames / profileFPS : 0.0;

      asset.width = mlt_properties_get_int(props, "width");
      asset.height = mlt_properties_get_int(props, "height");

      if (videoIndex >= 0)
        {
          asset.mediaType = VEMediaTypeVideo;
          asset.durationSeconds = duration;
          asset.framesPerSecond = fps;
        }
      else if (audioIndex >= 0)
        {
          asset.mediaType = VEMediaTypeAudio;
          asset.durationSeconds = duration;
          asset.framesPerSecond = fps;
        }
      else
        {
          /* Still image producers have neither stream index; images carry
           * duration 0 by model convention (SPEC 21). */
          asset.mediaType = VEMediaTypeImage;
          asset.durationSeconds = 0.0;
          asset.framesPerSecond = 0.0;
        }

      asset.hasAudio = audioIndex >= 0;
      asset.audioSampleRate =
        mlt_properties_get_int(props, "meta.media.sample_rate");
      if (asset.audioSampleRate <= 0)
        asset.audioSampleRate = mlt_properties_get_int(props, "frequency");
      asset.audioChannels =
        mlt_properties_get_int(props, "meta.media.channels");
      if (asset.audioChannels <= 0)
        asset.audioChannels = mlt_properties_get_int(props, "channels");
      if (!asset.hasAudio)
        {
          asset.audioSampleRate = 0;
          asset.audioChannels = 0;
        }
      asset.metadata = VEProbePlistSafeMetadata(props);
      ok = YES;
    }

  if (producer)
    mlt_producer_close(producer);
  mlt_profile_close(profile);
  return ok;
}

@end
