/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProbeWorker.h"
#import "VEToolLocator.h"
#import "NSTask+VELaunch.h"

NSString * const VEImportErrorDomain = @"VEImportErrorDomain";

/* Under this key in an asset's metadata, for sound with a cover. */
static NSString * const kCoverKey = @"cover_art";

@implementation VEProbeWorker

+ (BOOL)assetHasPicture:(VEMediaAsset *)asset
{
  return asset.mediaType != VEMediaTypeAudio
    || asset.metadata[kCoverKey] != nil;
}

+ (NSSet<NSString *> *)pictureExtensions
{
  static NSSet<NSString *> *extensions = nil;
  @synchronized (self)
    {
      if (extensions == nil)
        extensions = [[NSSet alloc] initWithObjects: @"png", @"jpg",
          @"jpeg", @"tiff", @"tif", @"bmp", @"gif", @"heic", @"heif",
          @"avif", @"webp", nil];
    }
  return extensions;
}

static NSError *ProbeError(VEImportError code, NSString *message)
{
  return [NSError errorWithDomain: VEImportErrorDomain
                             code: code
                         userInfo: @{ NSLocalizedDescriptionKey: message }];
}

/* What ffprobe says to the given question, or nil with a filled error.
 * Synchronous by design: the import queue calls this on worker threads. */
- (NSDictionary *)runFFProbe:(NSURL *)url
                   arguments:(NSArray<NSString *> *)arguments
                       error:(NSError **)error
{
  NSString *ffprobe = [VEToolLocator pathOfExecutable: @"ffprobe"];
  if (ffprobe == nil)
    {
      if (error)
        *error = ProbeError(VEImportErrorUnsupportedFile,
          _(@"ffprobe was not found. VideoEdit needs FFmpeg to read "
            @"media files."));
      return nil;
    }

  NSTask *task = [[NSTask new] autorelease];
  task.launchPath = ffprobe;
  task.arguments = [[@[ @"-v", @"quiet", @"-print_format", @"json" ]
    arrayByAddingObjectsFromArray: arguments]
      arrayByAddingObject: url.path];
  NSPipe *stdoutPipe = [NSPipe pipe];
  task.standardOutput = stdoutPipe;
  task.standardError = [NSFileHandle fileHandleWithNullDevice];

  [task launchRegistered];
  NSData *output = [[stdoutPipe fileHandleForReading] readDataToEndOfFile];
  [task waitForExit];

  if ([task terminationStatus] != 0)
    {
      if (error)
        *error = ProbeError(VEImportErrorUnsupportedFile,
          _(@"The media could not be opened. The file may be damaged "
            @"or in an unsupported format."));
      return nil;
    }

  NSDictionary *report =
    [NSJSONSerialization JSONObjectWithData: output options: 0 error: nil];
  if (![report isKindOfClass: [NSDictionary class]])
    {
      if (error)
        *error = ProbeError(VEImportErrorProbeFailed,
          _(@"The media information could not be read."));
      return nil;
    }
  return report;
}

/* Where the last packet from a time on ends, 0 when there is none, and
 * whether ffprobe complained on the way there. */
- (double)endOfPackets:(NSURL *)url from:(double)start failed:(BOOL *)failed
{
  NSTask *task = [[NSTask new] autorelease];
  task.launchPath = [VEToolLocator pathOfExecutable: @"ffprobe"];
  task.arguments = @[ @"-v", @"error", @"-read_intervals",
    [NSString stringWithFormat: @"%.3f%%", start], @"-show_entries",
    @"packet=pts_time,duration_time", @"-of", @"csv=p=0", url.path ];
  /* Both into one pipe, so that neither can fill up unread. */
  NSPipe *pipe = [NSPipe pipe];
  task.standardOutput = pipe;
  task.standardError = pipe;
  [task launchRegistered];
  NSData *output = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitForExit];
  NSString *text = [[[NSString alloc] initWithData: output
                       encoding: NSISOLatin1StringEncoding] autorelease];
  double end = 0.0;
  NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
  for (NSString *line in [text componentsSeparatedByString: @"\n"])
    {
      if ([line length] == 0 || [line hasPrefix: @"N/A"]
          || [line hasPrefix: @"-"])
        continue;
      if (![digits characterIsMember: [line characterAtIndex: 0]])
        {
          *failed = YES;
          continue;
        }
      NSArray *parts = [line componentsSeparatedByString: @","];
      end = MAX(end, [parts[0] doubleValue]
                       + ([parts count] > 1 ? [parts[1] doubleValue] : 0.0));
    }
  return end;
}

/* A file that was copied only in part says at its front how long it was.
 * Returns how much of it is there; only a file without an end is read
 * through for that. */
- (double)readableSeconds:(NSURL *)url ofSeconds:(double)duration
{
  BOOL failed = NO;
  double tail = [self endOfPackets: url from: MAX(0.0, duration - 1.0)
                            failed: &failed];
  if (tail > duration - 1.0)
    return duration;
  failed = NO;
  double end = [self endOfPackets: url from: 0.0 failed: &failed];
  return failed && end < duration - 0.5 ? end : duration;
}

/* Degrees by which a stream or frame is to be turned for showing it. */
static int RotationOfSideData(NSArray *sideData)
{
  for (NSDictionary *entry in sideData)
    if (entry[@"rotation"] != nil)
      return [entry[@"rotation"] intValue];
  return 0;
}

/* Phones store the picture as the sensor saw it and note how the phone was
 * held: in the stream of a video, in the first frame of a photo. */
- (BOOL)isTurnedOnItsSide:(NSDictionary *)videoStream
                    image:(BOOL)isImage
                   frames:(NSArray *)frames
                      url:(NSURL *)url
{
  int rotation = RotationOfSideData(videoStream[@"side_data_list"]);
  if (isImage)
    {
      /* The first report already has the frame when the file was taken
       * for a photo by its name, and when that frame is of this stream. */
      NSDictionary *frame = nil;
      for (NSDictionary *candidate in frames)
        if ([candidate[@"stream_index"] isEqual: videoStream[@"index"]])
          {
            frame = candidate;
            break;
          }
      if (frame == nil)
        {
          NSDictionary *report =
            [self runFFProbe: url
                   arguments: @[ @"-select_streams", @"v:0",
                                 @"-read_intervals", @"%+#1",
                                 @"-show_frames" ]
                       error: NULL];
          frame = [report[@"frames"] firstObject];
        }
      rotation = RotationOfSideData(frame[@"side_data_list"]);
    }
  return abs(rotation) % 180 == 90;
}

/* Still pictures arrive as video of one frame. The container tells them
 * apart: the same codecs are also used by cameras (Motion JPEG) and
 * screen recorders (PNG) for real videos. */
static BOOL IsStillPicture(NSDictionary *videoStream, NSDictionary *format)
{
  NSString *container = format[@"format_name"];
  if ([container rangeOfString: @"image2"].location != NSNotFound
      || [container hasSuffix: @"_pipe"] || [container isEqual: @"gif"])
    return YES;
  NSString *brand = [format[@"tags"][@"major_brand"] lowercaseString];
  return [@[ @"avif", @"heic", @"heix", @"mif1" ] containsObject: brand];
}

static double RateFromText(NSString *text)
{
  NSArray *parts = [text componentsSeparatedByString: @"/"];
  double numerator = [[parts firstObject] doubleValue];
  double denominator = [parts count] > 1 ? [parts[1] doubleValue] : 1.0;
  return denominator > 0.0 ? numerator / denominator : 0.0;
}

/* The nominal rate, except for a phone video of varying rate: there it is
 * the finest step between two pictures, up to 90000 a second. */
static double FrameRateOfStream(NSDictionary *videoStream)
{
  double nominal = RateFromText(videoStream[@"r_frame_rate"]);
  double average = RateFromText(videoStream[@"avg_frame_rate"]);
  return average > 0.0 && nominal > average * 1.1 ? average : nominal;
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

  if ([attrs fileSize] == 0)
    {
      if (error)
        *error = ProbeError(VEImportErrorUnsupportedFile,
          _(@"The file is empty. It may not have been copied to the end."));
      return NO;
    }

  /* A photo is asked for its first frame in the same go: that is where a
   * phone notes how it was held, and every start of ffprobe costs more
   * than the question. Of anything else the first frame says nothing
   * that is needed. */
  NSArray<NSString *> *questions = @[ @"-show_format", @"-show_streams" ];
  if ([[VEProbeWorker pictureExtensions] containsObject:
         [[path pathExtension] lowercaseString]])
    questions = [questions arrayByAddingObjectsFromArray:
      @[ @"-read_intervals", @"%+#1", @"-show_frames" ]];
  NSError *probeError = nil;
  NSDictionary *report =
    [self runFFProbe: asset.fileURL
           arguments: questions
               error: &probeError];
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
  BOOL hasCover = NO;
  for (NSDictionary *stream in streams)
    {
      NSString *type = stream[@"codec_type"];
      /* The cover of a song is no film. */
      if ([type isEqual: @"video"]
          && [stream[@"disposition"][@"attached_pic"] boolValue])
        hasCover = YES;
      else if ([type isEqual: @"video"] && !videoStream)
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

  VEMediaType mediaType = VEMediaTypeAudio;
  if (videoStream)
    mediaType = IsStillPicture(videoStream, format)
      ? VEMediaTypeImage : VEMediaTypeVideo;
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
  if (mediaType != VEMediaTypeImage && duration <= 0.0)
    {
      if (error)
        *error = ProbeError(VEImportErrorUnsupportedFile,
          _(@"The file does not say how long it is. The recording may not "
            @"have been finished properly."));
      return NO;
    }
  if (mediaType != VEMediaTypeImage)
    {
      double there = [self readableSeconds: asset.fileURL
                                 ofSeconds: duration];
      if (there < duration && there < 0.5)
        {
          if (error)
            *error = ProbeError(VEImportErrorUnsupportedFile,
              _(@"Only the beginning of the file is there. It may not have "
                @"been copied to the end."));
          return NO;
        }
      duration = there;
    }
  /* Images carry zero duration per model convention (SPEC 21). */
  asset.durationSeconds
    = (mediaType == VEMediaTypeImage) ? 0.0 : duration;

  /* Video geometry. */
  if (videoStream)
    {
      int width = [videoStream[@"width"] intValue];
      int height = [videoStream[@"height"] intValue];
      BOOL turned = [self isTurnedOnItsSide: videoStream
                                      image: mediaType == VEMediaTypeImage
                                     frames: report[@"frames"]
                                        url: asset.fileURL];
      asset.width = turned ? height : width;
      asset.height = turned ? width : height;
      asset.framesPerSecond = mediaType == VEMediaTypeImage
        ? 0.0 : FrameRateOfStream(videoStream);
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
  if (hasCover && mediaType == VEMediaTypeAudio)
    metadata[kCoverKey] = @"1";
  asset.metadata = metadata;

  return YES;
}

@end
