/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProbeWorker.h"
#import "VEToolLocator.h"

NSString * const VEImportErrorDomain = @"VEImportErrorDomain";

@implementation VEProbeWorker

/* Runs ffprobe and returns its JSON report, or nil with a filled error.
 * Synchronous by design: the import queue calls this on worker threads. */
- (NSDictionary *)runFFProbe:(NSURL *)url error:(NSError **)error
{
  NSString *ffprobe = [VEToolLocator pathOfExecutable: @"ffprobe"];
  if (ffprobe == nil)
    {
      if (error)
        *error = [NSError errorWithDomain: VEImportErrorDomain
                                     code: VEImportErrorUnsupportedFile
                                 userInfo: @{
            NSLocalizedDescriptionKey:
              _(@"ffprobe was not found. VideoEdit needs FFmpeg to read "
                @"media files.")
          }];
      return nil;
    }

  NSTask *task = [NSTask new];
  task.launchPath = ffprobe;
  task.arguments = @[@"-v", @"quiet",
                     @"-print_format", @"json",
                     @"-show_format", @"-show_streams",
                     url.path];
  NSPipe *stdoutPipe = [NSPipe pipe];
  task.standardOutput = stdoutPipe;
  /* Drain stderr through a pipe so a chatty probe cannot deadlock. */
  task.standardError = [NSPipe pipe];

  [task launch];
  NSData *output = [[stdoutPipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];

  if ([task terminationStatus] != 0)
    {
      if (error)
        *error = [NSError errorWithDomain: VEImportErrorDomain
                                     code: VEImportErrorUnsupportedFile
                                 userInfo: @{
            NSLocalizedDescriptionKey:
              _(@"The media could not be opened. The file may be damaged "
                @"or in an unsupported format.")
          }];
      return nil;
    }

  NSDictionary *report =
    [NSJSONSerialization JSONObjectWithData: output options: 0 error: nil];
  if (![report isKindOfClass: [NSDictionary class]])
    {
      if (error)
        *error = [NSError errorWithDomain: VEImportErrorDomain
                                     code: VEImportErrorProbeFailed
                                 userInfo: @{
            NSLocalizedDescriptionKey:
              _(@"The media information could not be read.")
          }];
      return nil;
    }
  return report;
}

- (BOOL)probeAsset:(VEMediaAsset *)asset error:(NSError **)error
{
  if (!asset.fileURL)
    {
      if (error)
        *error = [NSError errorWithDomain: VEImportErrorDomain
                                     code: VEImportErrorProbeFailed
                                 userInfo: @{
            NSLocalizedDescriptionKey:
              _(@"The media could not be opened because no file was given.")
          }];
      return NO;
    }

  NSString *path = asset.fileURL.path;
  NSDictionary *attrs = [[NSFileManager defaultManager]
        attributesOfItemAtPath: path error: nil];
  if (!attrs)
    {
      if (error)
        *error = [NSError errorWithDomain: VEImportErrorDomain
                                     code: VEImportErrorProbeFailed
                                 userInfo: @{
            NSLocalizedDescriptionKey:
              [NSString stringWithFormat:
                  _(@"The media could not be opened. The file at %@ may "
                    @"have been moved or deleted."), path.lastPathComponent]
          }];
      return NO;
    }

  NSError *probeError = nil;
  NSDictionary *report = [self runFFProbe: asset.fileURL error: &probeError];
  if (!report)
    {
      if (error)
        *error = probeError;
      return NO;
    }

  NSDictionary *format = report[@"format"];
  NSArray *streams = report[@"streams"];
  if (![streams isKindOfClass: [NSArray class]])
    streams = @[];

  NSDictionary *videoStream = nil;
  NSDictionary *audioStream = nil;
  for (NSDictionary *stream in streams)
    {
      NSString *type = stream[@"codec_type"];
      if ([type isEqual: @"video"] && !videoStream)
        videoStream = stream;
      else if ([type isEqual: @"audio"] && !audioStream)
        audioStream = stream;
    }

  if (!videoStream && !audioStream)
    {
      if (error)
        *error = [NSError errorWithDomain: VEImportErrorDomain
                                     code: VEImportErrorUnsupportedFile
                                 userInfo: @{
            NSLocalizedDescriptionKey:
              _(@"This file type could not be imported. No usable video or "
                @"audio track was found.")
          }];
      return NO;
    }

  /* Still-image codecs surface as one-frame video streams; classify them
   * as images so the library shows thumbnails, not fake movie clips. */
  static NSSet *imageCodecs = nil;
  if (!imageCodecs)
    {
      @synchronized ([VEProbeWorker class])
        {
          if (!imageCodecs)
            /* Process-lifetime static: allocate owned so later import
             * threads (which each get their own autorelease pool) do not
             * hit a freed set. */
            imageCodecs =
              [[NSSet alloc] initWithArray: @[ @"png", @"mjpeg", @"jpeg",
                                               @"bmp", @"gif", @"tiff",
                                               @"webp" ]];
        }
    }

  VEMediaType mediaType = VEMediaTypeAudio;
  if (videoStream)
    {
      NSString *codecName = videoStream[@"codec_name"];
      NSString *formatName = format[@"format_name"];
      BOOL looksLikeImage =
        codecName && [imageCodecs containsObject: codecName];
      if (!looksLikeImage && formatName
          && ([formatName rangeOfString: @"image2"].location != NSNotFound
              || [formatName rangeOfString: @"pipe"].location != NSNotFound))
        looksLikeImage = YES;

      mediaType = looksLikeImage ? VEMediaTypeImage : VEMediaTypeVideo;
    }
  asset.mediaType = mediaType;

  /* Identification. */
  if (!asset.uniqueID)
    asset.uniqueID = [[NSUUID UUID] UUIDString];
  asset.name = asset.fileURL.lastPathComponent;

  /* Timing. */
  double duration = 0.0;
  NSString *durationText = format[@"duration"];
  if (durationText)
    duration = durationText.doubleValue;
  else if (videoStream[@"duration"])
    duration = [videoStream[@"duration"] doubleValue];
  /* Images carry zero duration per model convention (SPEC 21). */
  asset.durationSeconds
    = (mediaType == VEMediaTypeImage) ? 0.0 : duration;

  /* Video geometry. */
  if (videoStream)
    {
      asset.width = [videoStream[@"width"] intValue];
      asset.height = [videoStream[@"height"] intValue];

      /* r_frame_rate is a rational string like "30000/1001". */
      NSString *rateText = videoStream[@"r_frame_rate"];
      if (rateText)
        {
          NSArray *parts = [rateText componentsSeparatedByString: @"/"];
          double numerator = [parts.firstObject doubleValue];
          double denominator =
            parts.count > 1 ? [parts[1] doubleValue] : 1.0;
          if (denominator > 0 && numerator > 0)
            asset.framesPerSecond = numerator / denominator;
        }
    }
  else
    {
      asset.width = 0;
      asset.height = 0;
    }

  /* Audio properties. */
  asset.hasAudio = (audioStream != nil);
  asset.audioSampleRate = [audioStream[@"sample_rate"] intValue];
  asset.audioChannels = [audioStream[@"channels"] intValue];

  /* File facts. */
  asset.fileSizeBytes = [attrs[NSFileSize] longLongValue];
  asset.creationDate = attrs[NSFileCreationDate];

  /* Probe metadata travels into the project file verbatim, so only
   * strings and numbers go in (SPEC 30 plist-safe requirement). */
  NSMutableDictionary *metadata = [NSMutableDictionary dictionary];
  NSString *containerName
    = format[@"format_long_name"] ?: format[@"format_name"];
  if ([containerName isKindOfClass: [NSString class]])
    metadata[@"container_name"] = containerName;
  if (videoStream[@"codec_name"])
    metadata[@"video_codec"] = videoStream[@"codec_name"];
  if (audioStream[@"codec_name"])
    metadata[@"audio_codec"] = audioStream[@"codec_name"];
  if (format[@"bit_rate"])
    metadata[@"bit_rate"] = format[@"bit_rate"];
  asset.metadata = metadata;

  return YES;
}

@end
