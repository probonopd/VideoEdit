/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEWaveformStore.h"
#import "VEToolLocator.h"
#import "VEProbeWorker.h"
#import "VEMediaAsset.h"
#import "NSTask+VELaunch.h"

const int kVEPeaksPerSecond = 100;

/* Analysis is capped because waveform drawing never needs more than the
 * first half hour to stay useful while keeping import fast. */
static const long long kMaxAnalysisSeconds = 30 * 60;

@implementation VEWaveformStore
{
  NSString *_cacheBaseDirectory;
}

+ (instancetype)sharedStore
{
  static VEWaveformStore *store = nil;
  if (!store)
    store = [VEWaveformStore new];
  return store;
}

+ (NSString *)cacheBaseDirectory
{
  return [[self sharedStore] baseDirectory];
}

+ (void)setCacheBaseDirectory:(NSString *)path
{
  [[self sharedStore] setBaseDirectory: path];
}

+ (NSString *)cacheDirectoryForKind:(NSString *)kind
{
  NSString *base = [self cacheBaseDirectory];
  if (!base)
    return nil;
  NSString *dir = [base stringByAppendingPathComponent: kind];
  [[NSFileManager defaultManager] createDirectoryAtPath: dir
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: nil];
  return dir;
}

- (NSString *)defaultBaseDirectory
{
  NSArray *supportDirs = NSSearchPathForDirectoriesInDomains(
      NSApplicationSupportDirectory, NSUserDomainMask, YES);
  NSString *support = supportDirs.firstObject;
  if (!support)
    return nil;
  return [support stringByAppendingPathComponent:
                        @"VideoEdit"];
}

- (NSString *)baseDirectory
{
  if (!_cacheBaseDirectory)
    _cacheBaseDirectory = [[self defaultBaseDirectory] copy];
  return _cacheBaseDirectory;
}

- (void)setBaseDirectory:(NSString *)path
{
  _cacheBaseDirectory = [path copy];
}

- (NSString *)peakFilePathForAssetID:(NSString *)assetID
{
  NSString *dir = [VEWaveformStore cacheDirectoryForKind: @"Waveforms"];
  if (!dir || !assetID)
    return nil;
  return [[dir stringByAppendingPathComponent: assetID]
            stringByAppendingPathExtension: @"vepeak"];
}

/* The cache file is a plist dictionary with "rate" and "peaks" keys -
 * inspectable and versionable like every other file we write (SPEC 39). */
- (NSArray<NSNumber *> *)peaksForAssetID:(NSString *)assetID
                      outPeaksPerSecond:(double *)outRate
{
  NSString *path = [self peakFilePathForAssetID: assetID];
  if (!path)
    return nil;
  NSDictionary *contents =
    [NSDictionary dictionaryWithContentsOfFile: path];
  if (!contents)
    return nil;
  double rate = [contents[@"rate"] doubleValue];
  if (rate <= 0)
    return nil;
  if (outRate)
    *outRate = rate;
  return contents[@"peaks"];
}

- (BOOL)generatePeaksForAsset:(VEMediaAsset *)asset error:(NSError **)error
{
  if (!asset.fileURL || !asset.uniqueID)
    {
      if (error)
        *error = [NSError errorWithDomain: VEImportErrorDomain
                                     code: VEImportErrorAnalysisFailed
                                 userInfo: @{
            NSLocalizedDescriptionKey:
              _(@"Audio analysis could not start for this media.")
          }];
      return NO;
    }

  /* Downsample hard: peaks only need envelope resolution, and a low
   * stream rate keeps memory flat even for hours-long files. */
  NSString *ffmpeg = [VEToolLocator pathOfExecutable: @"ffmpeg"];
  if (ffmpeg == nil)
    {
      if (error)
        *error = [NSError errorWithDomain: VEImportErrorDomain
                                     code: VEImportErrorAnalysisFailed
                                 userInfo: @{
            NSLocalizedDescriptionKey:
              _(@"ffmpeg was not found. VideoEdit needs FFmpeg to read the "
                @"sound of a clip.")
          }];
      return NO;
    }

  NSTask *task = [[NSTask new] autorelease];
  task.launchPath = ffmpeg;
  task.arguments = @[
    @"-nostdin", @"-v", @"quiet",
    @"-i", asset.fileURL.path,
    @"-vn", @"-ac", @"1", @"-ar", @"8000",
    @"-f", @"s16le", @"pipe:1"
  ];
  NSPipe *pipe = [NSPipe pipe];
  task.standardOutput = pipe;
  task.standardError = [NSPipe pipe];

  NSFileHandle *handle = [pipe fileHandleForReading];
  [task launchRegistered];

  int sampleRate = 8000;
  NSInteger samplesPerBucket = sampleRate / kVEPeaksPerSecond;
  NSMutableArray<NSNumber *> *peaks = [NSMutableArray array];

  /* Incremental reads keep memory bounded regardless of media length. */
  NSMutableData *buffer = [NSMutableData data];
  NSData *chunk;
  long long samplesSeen = 0;
  long long maxSamples = kMaxAnalysisSeconds * sampleRate;
  BOOL cancelledEarly = NO;
  while ((chunk = [handle readDataOfLength: 64 * 1024]).length > 0)
    {
      [buffer appendData: chunk];
      const int16_t *samples = buffer.bytes;
      NSUInteger available = buffer.length / sizeof(int16_t);

      NSUInteger buckets = available / samplesPerBucket;
      for (NSUInteger b = 0; b < buckets; b++)
        {
          int16_t peak = 0;
          for (NSInteger i = 0; i < samplesPerBucket; i++)
            {
              int16_t value = samples[b * samplesPerBucket + i];
              if (value < 0)
                value = -value;
              if (value > peak)
                peak = value;
            }
          samplesSeen += samplesPerBucket;
          if (samplesSeen > maxSamples)
            {
              cancelledEarly = YES;
              break;
            }
          [peaks addObject: @(peak / 32768.0)];
        }

      /* Keep the trailing partial bucket for the next chunk. */
      NSUInteger consumedBytes = buckets * samplesPerBucket * sizeof(int16_t);
      if (consumedBytes > 0)
        [buffer replaceBytesInRange: NSMakeRange(0, consumedBytes)
                          withBytes: NULL
                             length: 0];
      if (cancelledEarly)
        break;
    }
  /* Nobody reads the rest, and ffmpeg would wait for that forever: a
   * closed pipe ends it, a signal does not while it is writing. */
  if (cancelledEarly)
    [handle closeFile];
  [task waitUntilExit];

  if (peaks.count == 0 && !cancelledEarly)
    {
      if (error)
        *error = [NSError errorWithDomain: VEImportErrorDomain
                                     code: VEImportErrorAnalysisFailed
                                 userInfo: @{
            NSLocalizedDescriptionKey:
              _(@"The audio could not be analyzed.")
          }];
      return NO;
    }

  NSDictionary *record = @{ @"rate": @(kVEPeaksPerSecond),
                            @"peaks": peaks };
  NSString *path = [self peakFilePathForAssetID: asset.uniqueID];
  NSData *data = [NSPropertyListSerialization
      dataWithPropertyList: record
                    format: NSPropertyListXMLFormat_v1_0
                   options: 0
                     error: nil];
  /* Atomic write so a crash never leaves a torn cache file behind. */
  NSString *tmpPath =
    [path stringByAppendingFormat: @".%d.tmp", (int) getpid()];
  [data writeToFile: tmpPath atomically: YES];
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm removeItemAtPath: path error: nil];
  if (![fm moveItemAtPath: tmpPath toPath: path error: nil])
    {
      [fm removeItemAtPath: tmpPath error: nil];
      if (error)
        *error = [NSError errorWithDomain: VEImportErrorDomain
                                     code: VEImportErrorAnalysisFailed
                                 userInfo: @{
            NSLocalizedDescriptionKey:
              _(@"The audio analysis could not be saved.")
          }];
      return NO;
    }
  return YES;
}

@end
