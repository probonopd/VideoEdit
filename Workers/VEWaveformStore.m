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
#include <unistd.h>

const int kVEPeaksPerSecond = 100;

/* Analysis is capped because waveform drawing never needs more than the
 * first half hour to stay useful while keeping import fast. */
static const long long kMaxAnalysisSeconds = 30 * 60;

static const char kPeakMagic[4] = { 'V', 'E', 'P', 'K' };
static const NSUInteger kPeakHeader = 16;

static uint32_t ReadLE32(const uint8_t *bytes)
{
  return (uint32_t)bytes[0] | ((uint32_t)bytes[1] << 8)
    | ((uint32_t)bytes[2] << 16) | ((uint32_t)bytes[3] << 24);
}

static void WriteLE32(uint8_t *bytes, uint32_t value)
{
  bytes[0] = value & 0xFF;
  bytes[1] = (value >> 8) & 0xFF;
  bytes[2] = (value >> 16) & 0xFF;
  bytes[3] = (value >> 24) & 0xFF;
}

@implementation VEPeaks
{
  /* The file as it is; the values begin after the header. */
  NSData *_data;
}

+ (NSData *)dataWithValues:(const uint16_t *)values
                     count:(NSUInteger)count
                      rate:(int)rate
{
  NSMutableData *data =
    [NSMutableData dataWithLength: kPeakHeader + count * 2];
  uint8_t *bytes = [data mutableBytes];
  memcpy(bytes, kPeakMagic, 4);
  WriteLE32(bytes + 4, 1);
  WriteLE32(bytes + 8, (uint32_t)rate);
  WriteLE32(bytes + 12, (uint32_t)count);
  for (NSUInteger i = 0; i < count; i++)
    {
      bytes[kPeakHeader + i * 2] = values[i] & 0xFF;
      bytes[kPeakHeader + i * 2 + 1] = values[i] >> 8;
    }
  return data;
}

/* Caches written before the peaks had a format of their own hold a
 * property list of numbers; they stay good. */
+ (NSData *)dataOfPropertyList:(NSData *)data
{
  id list = [NSPropertyListSerialization
    propertyListWithData: data
                 options: NSPropertyListImmutable
                  format: NULL
                   error: NULL];
  if (![list isKindOfClass: [NSDictionary class]])
    return nil;
  NSArray *numbers = list[@"peaks"];
  int rate = [list[@"rate"] intValue];
  if (![numbers isKindOfClass: [NSArray class]] || rate <= 0)
    return nil;
  NSUInteger count = [numbers count];
  uint16_t *values = malloc(MAX(count, (NSUInteger)1) * sizeof(uint16_t));
  NSUInteger i = 0;
  for (NSNumber *number in numbers)
    values[i++] = (uint16_t)lround(
      MAX(0.0, MIN(1.0, [number doubleValue])) * 32768.0);
  NSData *converted = [self dataWithValues: values count: count rate: rate];
  free(values);
  return converted;
}

+ (instancetype)peaksWithData:(NSData *)data
{
  if ([data length] < kPeakHeader
      || memcmp([data bytes], kPeakMagic, 4) != 0)
    data = data != nil ? [self dataOfPropertyList: data] : nil;
  if (data == nil)
    return nil;
  const uint8_t *bytes = [data bytes];
  if (ReadLE32(bytes + 4) != 1 || ReadLE32(bytes + 8) == 0
      || kPeakHeader + (NSUInteger)ReadLE32(bytes + 12) * 2 > [data length])
    return nil;
  VEPeaks *peaks = [[[self alloc] init] autorelease];
  peaks->_data = [data retain];
  peaks->_rate = ReadLE32(bytes + 8);
  peaks->_count = ReadLE32(bytes + 12);
  return peaks;
}

- (void)dealloc
{
  [_data release];
  [super dealloc];
}

- (double)valueAtIndex:(NSUInteger)index
{
  if (index >= _count)
    [NSException raise: NSRangeException
                format: @"Peak %lu of %lu", (unsigned long)index,
                        (unsigned long)_count];
  const uint8_t *bytes = (const uint8_t *)[_data bytes] + kPeakHeader
    + index * 2;
  return (bytes[0] | (bytes[1] << 8)) / 32768.0;
}

@end

NSString * const VEFolderSizeDidChangeNotification =
  @"VEFolderSizeDidChangeNotification";

@implementation VEFolderSize
{
  NSString *(^_folder)(void);
  unsigned long long _bytes;
  /* Main thread only. */
  BOOL _counting;
  /* Set from any thread. */
  volatile BOOL _stale;
}

- (instancetype)initWithFolder:(NSString *(^)(void))folder
{
  self = [super init];
  if (self != nil)
    {
      _folder = [folder copy];
      _stale = YES;
    }
  return self;
}

- (void)dealloc
{
  [_folder release];
  [super dealloc];
}

- (unsigned long long)bytes
{
  if (_stale && !_counting)
    {
      _counting = YES;
      _stale = NO;
      [NSThread detachNewThreadSelector: @selector(countFolder:)
                               toTarget: self
                             withObject: _folder()];
    }
  return _bytes;
}

- (void)contentsDidChange
{
  _stale = YES;
}

- (void)setEmpty
{
  _stale = NO;
  [self takeCount: @0];
}

/* Its own thread. */
- (void)countFolder:(NSString *)folder
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  unsigned long long total = 0;
  for (NSString *name in [fm contentsOfDirectoryAtPath: folder error: NULL])
    total += [[fm attributesOfItemAtPath:
      [folder stringByAppendingPathComponent: name] error: NULL] fileSize];
  [self performSelectorOnMainThread: @selector(deliverCount:)
                         withObject: @(total)
                      waitUntilDone: NO];
  [pool release];
}

/* Main thread. */
- (void)deliverCount:(NSNumber *)total
{
  _counting = NO;
  _countsDone++;
  [self takeCount: total];
}

- (void)takeCount:(NSNumber *)total
{
  if ([total unsignedLongLongValue] == _bytes)
    return;
  _bytes = [total unsignedLongLongValue];
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VEFolderSizeDidChangeNotification object: self];
}

@end

NSString * const VEWaveformStoreDidReadSoundFileNotification =
  @"VEWaveformStoreDidReadSoundFileNotification";

@implementation VEWaveformStore
{
  /* The files that were asked for: their VEPeaks, or NSNull while they are
   * read and when they have no sound. Main thread only. */
  NSMutableDictionary<NSString *, id> *_soundFiles;
  NSString *_cacheBaseDirectory;
}

- (void)dealloc
{
  [_soundFiles release];
  [super dealloc];
}

- (NSString *)idOfSoundFile:(NSString *)path
{
  return [[path lastPathComponent] stringByDeletingPathExtension];
}

- (VEPeaks *)peaksOfSoundFile:(NSString *)path
{
  id known = _soundFiles[path];
  if (known == nil)
    {
      if (_soundFiles == nil)
        _soundFiles = [[NSMutableDictionary alloc] init];
      known = [self peaksOfAssetID: [self idOfSoundFile: path]];
      _soundFiles[path] = known ?: [NSNull null];
      if (known == nil)
        [NSThread detachNewThreadSelector: @selector(readSoundFile:)
                                 toTarget: self
                               withObject: path];
    }
  return [known isKindOfClass: [VEPeaks class]] ? known : nil;
}

- (void)readSoundFile:(NSString *)path
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  signal(SIGPIPE, SIG_IGN);
  VEMediaAsset *file = [[VEMediaAsset new] autorelease];
  file.uniqueID = [self idOfSoundFile: path];
  file.fileURL = [NSURL fileURLWithPath: path];
  file.mediaType = VEMediaTypeAudio;
  file.hasAudio = YES;
  VEWaveformStore *reader = [[VEWaveformStore new] autorelease];
  reader.yieldsToOthers = YES;
  if ([reader generatePeaksForAsset: file error: NULL])
    [self performSelectorOnMainThread: @selector(didReadSoundFile:)
                           withObject: path
                        waitUntilDone: NO];
  [pool release];
}

- (void)didReadSoundFile:(NSString *)path
{
  VEPeaks *peaks = [self peaksOfAssetID: [self idOfSoundFile: path]];
  if (peaks == nil)
    return;
  _soundFiles[path] = peaks;
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VEWaveformStoreDidReadSoundFileNotification
                  object: self];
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

- (VEPeaks *)peaksOfAssetID:(NSString *)assetID
{
  NSString *path = [self peakFilePathForAssetID: assetID];
  NSData *data = path != nil ? [NSData dataWithContentsOfFile: path] : nil;
  return data != nil ? [VEPeaks peaksWithData: data] : nil;
}

- (NSArray<NSNumber *> *)peaksForAssetID:(NSString *)assetID
                      outPeaksPerSecond:(double *)outRate
{
  VEPeaks *peaks = [self peaksOfAssetID: assetID];
  if (peaks == nil)
    return nil;
  if (outRate)
    *outRate = peaks.rate;
  NSMutableArray<NSNumber *> *values =
    [NSMutableArray arrayWithCapacity: peaks.count];
  for (NSUInteger i = 0; i < peaks.count; i++)
    [values addObject: @([peaks valueAtIndex: i])];
  return values;
}

- (BOOL)generatePeaksForAsset:(VEMediaAsset *)asset error:(NSError **)error
{
  /* Looked up once: undoing "Locate Media" takes the file from the asset
   * while this is at work. */
  NSString *file = [asset.fileURL path];
  if (file == nil || !asset.uniqueID)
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
  NSArray<NSString *> *arguments = @[
    @"-nostdin", @"-v", @"quiet",
    @"-i", file,
    @"-vn", @"-ac", @"1", @"-ar", @"8000",
    @"-f", @"s16le", @"pipe:1"
  ];
  /* nice becomes ffmpeg, so this is still one program. A system without
   * it runs ffmpeg as it is. */
  NSString *nice = _yieldsToOthers
    ? [VEToolLocator pathOfExecutable: @"nice"] : nil;
  if (nice != nil)
    {
      task.launchPath = nice;
      task.arguments = [@[ @"-n", @"10", ffmpeg ]
        arrayByAddingObjectsFromArray: arguments];
    }
  else
    {
      task.launchPath = ffmpeg;
      task.arguments = arguments;
    }
  NSPipe *pipe = [NSPipe pipe];
  task.standardOutput = pipe;
  task.standardError = [NSFileHandle fileHandleWithNullDevice];

  NSFileHandle *handle = [pipe fileHandleForReading];
  [task launchRegistered];

  int sampleRate = 8000;
  NSInteger samplesPerBucket = sampleRate / kVEPeaksPerSecond;
  NSMutableData *peaks = [NSMutableData data];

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
          /* -32768 has no positive of its own in sixteen bits. */
          int peak = 0;
          for (NSInteger i = 0; i < samplesPerBucket; i++)
            {
              int value = samples[b * samplesPerBucket + i];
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
          uint16_t stored = (uint16_t)peak;
          [peaks appendBytes: &stored length: sizeof(stored)];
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
  [task waitForExit];

  if (peaks.length == 0 && !cancelledEarly)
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

  NSString *path = [self peakFilePathForAssetID: asset.uniqueID];
  NSData *data = [VEPeaks dataWithValues: peaks.bytes
                                   count: peaks.length / sizeof(uint16_t)
                                    rate: kVEPeaksPerSecond];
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
